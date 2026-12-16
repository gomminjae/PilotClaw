use image::{DynamicImage, ImageFormat, ImageReader, Limits};
use std::{
    io::{BufRead, Seek},
    path::Path,
};

const MAX_DIMENSION: u32 = 8192;
const MAX_ALLOCATION: u64 = 128 * 1024 * 1024;

fn limits() -> Limits {
    let mut limits = Limits::default();
    limits.max_image_width = Some(MAX_DIMENSION);
    limits.max_image_height = Some(MAX_DIMENSION);
    limits.max_alloc = Some(MAX_ALLOCATION);
    limits
}

fn supported(format: ImageFormat) -> bool {
    matches!(format, ImageFormat::Png | ImageFormat::Jpeg)
}

pub fn format(path: &Path) -> Option<ImageFormat> {
    ImageFormat::from_path(path)
        .ok()
        .filter(|format| supported(*format))
}

pub fn decode(name: &str, source: impl BufRead + Seek) -> Result<DynamicImage, String> {
    let kind = format(Path::new(name))
        .ok_or_else(|| format!("Unsupported image {name:?}. Use PNG or JPEG."))?;
    let mut reader = ImageReader::with_format(source, kind);
    reader.limits(limits());
    reader
        .decode()
        .map_err(|error| format!("Could not decode image {name:?}: {error}"))
}

#[cfg(any(target_os = "wasi", test))]
mod decoded {
    use super::*;
    use image::{ImageDecoder, metadata::Orientation};
    use std::io::Cursor;

    pub(super) const MAX_ENCODED: usize = 32 * 1024 * 1024;

    pub(super) fn decoder(bytes: &[u8]) -> Option<impl ImageDecoder + '_> {
        if bytes.len() > MAX_ENCODED {
            return None;
        }
        let format = image::guess_format(bytes)
            .ok()
            .filter(|format| supported(*format))?;
        let mut reader = ImageReader::with_format(Cursor::new(bytes), format);
        reader.limits(limits());
        let decoder = reader.into_decoder().ok()?;
        let (width, height) = decoder.dimensions();
        if width.max(height) > MAX_DIMENSION {
            return None;
        }
        let bytes = u64::from(width) * u64::from(height) * 4;
        (width > 0
            && height > 0
            && bytes <= MAX_ALLOCATION
            && decoder.total_bytes().max(bytes) <= MAX_ALLOCATION)
            .then_some(decoder)
    }

    pub(super) fn decode_image(
        bytes: &[u8],
        maximum: u32,
        transform: bool,
    ) -> Option<(DynamicImage, Orientation)> {
        let mut decoder = decoder(bytes)?;
        let mut orientation = decoder.orientation().unwrap_or(Orientation::NoTransforms);
        let mut image = DynamicImage::from_decoder(decoder).ok()?;
        if transform {
            image.apply_orientation(orientation);
            orientation = Orientation::NoTransforms;
        }
        if maximum > 0 && image.width().max(image.height()) > maximum {
            image = image.thumbnail(maximum, maximum);
        }
        Some((image, orientation))
    }
}

#[cfg(target_os = "wasi")]
mod abi {
    use super::{MAX_ALLOCATION, MAX_DIMENSION, decoded};
    use image::{
        DynamicImage, ImageDecoder, RgbaImage, codecs::jpeg::JpegEncoder, metadata::Orientation,
    };
    use std::{io::Cursor, ptr, slice};

    #[repr(C)]
    pub struct RasterBuffer {
        data: *mut u8,
        length: usize,
        width: u32,
        height: u32,
        orientation: u8,
    }

    impl RasterBuffer {
        fn new(bytes: Vec<u8>, width: u32, height: u32, orientation: Orientation) -> Self {
            let length = bytes.len();
            let data = Box::into_raw(bytes.into_boxed_slice()).cast::<u8>();
            Self {
                data,
                length,
                width,
                height,
                orientation: orientation.to_exif(),
            }
        }
    }

    // The guest supplies live buffers and owns the returned buffer until release.
    #[unsafe(no_mangle)]
    unsafe extern "C" fn pilotclaw_image_probe(data: *const u8, length: usize) -> i32 {
        if data.is_null() || length == 0 || length > decoded::MAX_ENCODED {
            return 0;
        }
        i32::from(decoded::decoder(unsafe { slice::from_raw_parts(data, length) }).is_some())
    }

    #[unsafe(no_mangle)]
    unsafe extern "C" fn pilotclaw_image_decode(
        data: *const u8,
        length: usize,
        maximum: u32,
        transform: i32,
        output: *mut RasterBuffer,
    ) -> i32 {
        if data.is_null() || output.is_null() || length == 0 || length > decoded::MAX_ENCODED {
            return 0;
        }
        let bytes = unsafe { slice::from_raw_parts(data, length) };
        let Some((image, orientation)) = decoded::decode_image(bytes, maximum, transform != 0)
        else {
            return 0;
        };
        let (width, height) = (image.width(), image.height());
        let result = RasterBuffer::new(image.into_rgba8().into_raw(), width, height, orientation);
        unsafe { output.write(result) };
        1
    }

    #[unsafe(no_mangle)]
    unsafe extern "C" fn pilotclaw_image_encode(
        data: *const u8,
        length: usize,
        width: u32,
        height: u32,
        orientation: u8,
        jpeg_quality: u8,
        output: *mut RasterBuffer,
    ) -> i32 {
        if data.is_null()
            || output.is_null()
            || width == 0
            || height == 0
            || width.max(height) > MAX_DIMENSION
            || length as u64 > MAX_ALLOCATION
            || u64::from(width) * u64::from(height) * 4 != length as u64
        {
            return 0;
        }
        let bytes = unsafe { slice::from_raw_parts(data, length) };
        let Some(raster) = RgbaImage::from_raw(width, height, bytes.to_vec()) else {
            return 0;
        };
        let mut image = DynamicImage::ImageRgba8(raster);
        image.apply_orientation(
            Orientation::from_exif(orientation).unwrap_or(Orientation::NoTransforms),
        );
        let mut encoded = Vec::new();
        let result = if jpeg_quality == 0 {
            image.write_to(&mut Cursor::new(&mut encoded), image::ImageFormat::Png)
        } else {
            JpegEncoder::new_with_quality(&mut encoded, jpeg_quality).encode_image(&image.to_rgb8())
        };
        if result.is_err() {
            return 0;
        }
        let result = RasterBuffer::new(
            encoded,
            image.width(),
            image.height(),
            Orientation::NoTransforms,
        );
        unsafe { output.write(result) };
        1
    }

    #[unsafe(no_mangle)]
    unsafe extern "C" fn pilotclaw_image_release(data: *mut u8, length: usize) {
        if !data.is_null() {
            drop(unsafe { Box::from_raw(ptr::slice_from_raw_parts_mut(data, length)) });
        }
    }
}

#[cfg(test)]
mod tests {
    use super::decoded;

    #[test]
    fn downsamples_without_enlarging_and_rejects_invalid_data() {
        let png = include_bytes!("../../../examples/ios-images/Resources/transparent.png");
        let (thumbnail, _) = decoded::decode_image(png, 36, true).unwrap();
        assert_eq!((thumbnail.width(), thumbnail.height()), (36, 24));
        let (original, _) = decoded::decode_image(png, 200, false).unwrap();
        assert_eq!((original.width(), original.height()), (72, 48));
        assert!(decoded::decode_image(&[1, 2, 3], 36, false).is_none());
    }
}

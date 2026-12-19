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
    use image::{
        AnimationDecoder, Frame, ImageDecoder, codecs::gif::GifDecoder, metadata::Orientation,
    };
    use std::io::Cursor;

    pub(super) const MAX_ENCODED: usize = 32 * 1024 * 1024;
    const MAX_GIF_FRAMES: usize = 4096;

    pub(super) struct Gif {
        pub(super) frames: Vec<(Frame, Option<u16>)>,
        pub(super) loop_count: Option<u16>,
    }

    pub(super) fn decode_gif(bytes: &[u8]) -> Option<Gif> {
        if bytes.len() > MAX_ENCODED {
            return None;
        }
        let mut decoder = GifDecoder::new(Cursor::new(bytes)).ok()?;
        decoder.set_limits(limits()).ok()?;
        let canvas_bytes = decoder.total_bytes();
        if canvas_bytes == 0 || canvas_bytes > MAX_ALLOCATION {
            return None;
        }
        // Each returned frame is a complete composited canvas. Bound the retained
        // frames separately from the decoder's working buffers.
        let frame_limit = MAX_GIF_FRAMES.min((MAX_ALLOCATION / canvas_bytes) as usize);
        let (delays, loop_count) = gif_metadata(bytes, frame_limit)?;
        let mut decoded = decoder.into_frames();
        let frames = delays
            .into_iter()
            .map(|delay| Some((decoded.next()?.ok()?, delay)))
            .collect::<Option<Vec<_>>>()?;
        (!frames.is_empty() && decoded.next().is_none()).then_some(Gif { frames, loop_count })
    }

    // The image decoder supplies composed frames but represents an absent delay
    // as zero. Walk the GIF blocks once to preserve optional metadata and bound
    // the retained canvases before starting pixel decoding.
    fn gif_metadata(
        mut bytes: &[u8],
        frame_limit: usize,
    ) -> Option<(Vec<Option<u16>>, Option<u16>)> {
        fn skip_palette(bytes: &mut &[u8], packed: u8) -> Option<()> {
            if packed & 0x80 != 0 {
                bytes.split_off(..3 * (2 << (packed & 7)))?;
            }
            Some(())
        }

        fn sub_block<'a>(bytes: &mut &'a [u8]) -> Option<&'a [u8]> {
            let size = *bytes.split_off(..1)?.first()?;
            bytes.split_off(..usize::from(size))
        }

        let header = bytes.split_off(..13)?;
        skip_palette(&mut bytes, header[10])?;
        let mut delays = Vec::new();
        let mut delay = None;
        let mut loop_count = None;
        loop {
            match bytes.split_off(..1)?[0] {
                0x3b => return Some((delays, loop_count)), // Trailer
                0x2c => {
                    // Image descriptor followed by LZW data
                    if delays.len() == frame_limit {
                        return None;
                    }
                    delays.push(delay.take());
                    let descriptor = bytes.split_off(..9)?;
                    skip_palette(&mut bytes, descriptor[8])?;
                    bytes.split_off(..1)?;
                }
                0x21 => match bytes.split_off(..1)?[0] {
                    0xf9 => {
                        // Graphics Control Extension
                        let [_, low, high, _] = sub_block(&mut bytes)? else {
                            return None;
                        };
                        delay = Some(u16::from_le_bytes([*low, *high]));
                    }
                    0xff => {
                        // Application Extension
                        let identifier = sub_block(&mut bytes)?;
                        if identifier.is_empty() {
                            continue;
                        }
                        if matches!(identifier, b"NETSCAPE2.0" | b"ANIMEXTS1.0") {
                            let sub = sub_block(&mut bytes)?;
                            if sub.is_empty() {
                                continue;
                            }
                            if let [1, low, high] = sub {
                                loop_count = Some(u16::from_le_bytes([*low, *high]));
                            }
                        }
                    }
                    0x01 => delay = None, // Plain text is a rendering block, too.
                    _ => {}
                },
                _ => return None,
            }
            while !sub_block(&mut bytes)?.is_empty() {}
        }
    }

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

#[cfg(any(target_os = "wasi", test))]
mod abi {
    use super::{MAX_ALLOCATION, MAX_DIMENSION, decoded};
    use image::{
        DynamicImage, Frame, ImageBuffer, Rgba, RgbaImage, codecs::jpeg::JpegEncoder, imageops,
        metadata::Orientation,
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

    struct GifFrames(std::vec::IntoIter<(Frame, Option<u16>)>);

    #[unsafe(no_mangle)]
    unsafe extern "C" fn pilotclaw_gif_create(
        data: *const u8,
        length: usize,
        count: *mut usize,
        loop_count: *mut i32,
    ) -> *mut GifFrames {
        if data.is_null()
            || count.is_null()
            || loop_count.is_null()
            || length == 0
            || length > decoded::MAX_ENCODED
        {
            return ptr::null_mut();
        }
        let bytes = unsafe { slice::from_raw_parts(data, length) };
        let Some(gif) = decoded::decode_gif(bytes) else {
            return ptr::null_mut();
        };
        unsafe {
            count.write(gif.frames.len());
            loop_count.write(gif.loop_count.map_or(-1, i32::from));
        }
        Box::into_raw(Box::new(GifFrames(gif.frames.into_iter())))
    }

    // Transfer each raster to the guest without copying the decoded pixels.
    #[unsafe(no_mangle)]
    unsafe extern "C" fn pilotclaw_gif_next(
        gif: *mut GifFrames,
        delay_centiseconds: *mut i32,
        output: *mut RasterBuffer,
    ) -> i32 {
        if gif.is_null() || delay_centiseconds.is_null() || output.is_null() {
            return 0;
        }
        let Some((frame, delay)) = (unsafe { (*gif).0.next() }) else {
            return 0;
        };
        let image = frame.into_buffer();
        let (width, height) = image.dimensions();
        let raster = RasterBuffer::new(image.into_raw(), width, height, Orientation::NoTransforms);
        unsafe {
            delay_centiseconds.write(delay.map_or(-1, i32::from));
            output.write(raster);
        }
        1
    }

    #[unsafe(no_mangle)]
    unsafe extern "C" fn pilotclaw_gif_release(gif: *mut GifFrames) {
        if !gif.is_null() {
            drop(unsafe { Box::from_raw(gif) });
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
        if data.is_null() || output.is_null() || !valid_raster(length, width, height) {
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
    unsafe extern "C" fn pilotclaw_image_thumbnail(
        data: *const u8,
        length: usize,
        width: u32,
        height: u32,
        maximum: u32,
        output: *mut RasterBuffer,
    ) -> i32 {
        if data.is_null()
            || output.is_null()
            || !valid_raster(length, width, height)
            || maximum == 0
        {
            return 0;
        }
        let bytes = unsafe { slice::from_raw_parts(data, length) };
        let Some(raster) = ImageBuffer::<Rgba<u8>, _>::from_raw(width, height, bytes) else {
            return 0;
        };
        let scale = (f64::from(maximum) / f64::from(width.max(height))).min(1.0);
        let width = (f64::from(width) * scale).round().max(1.0) as u32;
        let height = (f64::from(height) * scale).round().max(1.0) as u32;
        let image = imageops::thumbnail(&raster, width, height);
        let result = RasterBuffer::new(image.into_raw(), width, height, Orientation::NoTransforms);
        unsafe { output.write(result) };
        1
    }

    fn valid_raster(length: usize, width: u32, height: u32) -> bool {
        width > 0
            && height > 0
            && width.max(height) <= MAX_DIMENSION
            && length as u64 <= MAX_ALLOCATION
            && u64::from(width) * u64::from(height) * 4 == length as u64
    }

    #[unsafe(no_mangle)]
    unsafe extern "C" fn pilotclaw_image_release(data: *mut u8, length: usize) {
        if !data.is_null() {
            drop(unsafe { Box::from_raw(ptr::slice_from_raw_parts_mut(data, length)) });
        }
    }

    #[test]
    fn thumbnail_abi_does_not_enlarge_the_raster() {
        let pixels = [255u8; 24];
        let mut output = std::mem::MaybeUninit::uninit();
        let status = unsafe {
            pilotclaw_image_thumbnail(
                pixels.as_ptr(),
                pixels.len(),
                3,
                2,
                u32::MAX,
                output.as_mut_ptr(),
            )
        };
        assert_eq!(status, 1);
        let output = unsafe { output.assume_init() };
        assert_eq!(
            (output.width, output.height, output.length),
            (3, 2, pixels.len())
        );
        unsafe { pilotclaw_image_release(output.data, output.length) };
    }
}

#[cfg(test)]
mod tests {
    use super::decoded;
    use image::{Frame, Rgba, RgbaImage, codecs::gif::GifEncoder};

    #[test]
    fn downsamples_without_enlarging_and_rejects_invalid_data() {
        let png = include_bytes!("../../../examples/ios-images/Resources/transparent.png");
        let (thumbnail, _) = decoded::decode_image(png, 36, true).unwrap();
        assert_eq!((thumbnail.width(), thumbnail.height()), (36, 24));
        let (original, _) = decoded::decode_image(png, 200, false).unwrap();
        assert_eq!((original.width(), original.height()), (72, 48));
        assert!(decoded::decode_image(&[1, 2, 3], 36, false).is_none());
    }

    #[test]
    fn composes_partial_gif_frames_and_preserves_timing() {
        let bytes = include_bytes!("../../../examples/ios-gif/Resources/Sequence.gif");
        let gif = decoded::decode_gif(bytes).unwrap();
        assert_eq!(gif.loop_count, Some(0));
        let delays: Vec<_> = gif.frames.iter().map(|(_, delay)| *delay).collect();
        assert_eq!(
            delays,
            [None, Some(1), Some(2), Some(3), Some(4), Some(9), Some(130)]
        );

        let frame = |index: usize| gif.frames[index].0.buffer();
        assert!(
            gif.frames
                .iter()
                .all(|(frame, _)| frame.buffer().dimensions() == (48, 48))
        );
        assert_eq!(frame(1).get_pixel(12, 24).0, [232, 35, 42, 255]);
        assert_eq!(frame(1).get_pixel(36, 24).0, [27, 72, 233, 255]);
        assert_eq!(frame(2).get_pixel(36, 24), frame(0).get_pixel(36, 24));
        assert_eq!(frame(4).get_pixel(36, 24).0, [0, 0, 0, 0]);
        assert!(decoded::decode_gif(&bytes[..bytes.len() - 1]).is_none());
    }

    #[test]
    fn bounds_the_aggregate_gif_canvas_size() {
        let mut bytes = Vec::new();
        GifEncoder::new(&mut bytes)
            .encode_frames(
                (0..75).map(|_| Frame::new(RgbaImage::from_pixel(1, 1, Rgba([255, 0, 0, 255])))),
            )
            .unwrap();
        // The same small image blocks can be composed into different logical canvases.
        bytes[6..10].copy_from_slice(&[244, 1, 244, 1]); // 500 × 500
        let gif = decoded::decode_gif(&bytes).unwrap();
        assert_eq!(gif.frames.len(), 75);
        assert_eq!(gif.frames[74].0.buffer().dimensions(), (500, 500));
        drop(gif);
        bytes[6..10].copy_from_slice(&[0, 4, 0, 4]); // 1024 × 1024
        assert!(decoded::decode_gif(&bytes).is_none());
    }
}

use super::*;
use std::fs;

#[derive(Default)]
pub(super) struct SynchronizedInputs {
    pub(super) sources: Vec<PathBuf>,
    pub(super) catalogs: Vec<PathBuf>,
    pub(super) fonts: Vec<PathBuf>,
}

impl Project {
    pub(super) fn synchronized_inputs(
        &self,
        target_id: &str,
        target: &Object,
        paths: &ProjectPaths<'_>,
        can_bundle_files: bool,
    ) -> Result<SynchronizedInputs> {
        let mut inputs = SynchronizedInputs::default();
        for id in &target.file_system_synchronized_groups {
            let folder = self.object(id)?;
            let path = folder
                .path
                .as_deref()
                .ok_or("A synchronized Xcode folder has no path.")?;
            if folder.isa != "PBXFileSystemSynchronizedRootGroup" {
                return Err(format!(
                    "Expected a synchronized Xcode folder for {}.",
                    path.display()
                )
                .into());
            }
            if !folder.explicit_file_types.is_empty() || !folder.explicit_folders.is_empty() {
                return Err(format!(
                    "Synchronized Xcode folder {} uses explicit file types or folder references.",
                    path.display()
                )
                .into());
            }
            let root = self.reference_path(id, path, paths)?;
            let mut excluded = HashSet::new();
            for id in &folder.exceptions {
                let exception = self.object(id)?;
                if exception.isa != "PBXFileSystemSynchronizedBuildFileExceptionSet"
                    || exception.target.is_none()
                {
                    return Err(format!(
                        "Synchronized Xcode folder {} uses an unsupported build-phase exception.",
                        path.display()
                    )
                    .into());
                }
                if exception.target.as_deref() != Some(target_id) {
                    continue;
                }
                if !exception
                    .additional_compiler_flags_by_relative_path
                    .is_empty()
                    || !exception.attributes_by_relative_path.is_empty()
                    || !exception.platform_filters_by_relative_path.is_empty()
                    || !exception.public_headers.is_empty()
                    || !exception.private_headers.is_empty()
                {
                    return Err(format!(
                        "Synchronized Xcode folder {} uses unsupported per-file build settings.",
                        path.display()
                    )
                    .into());
                }
                excluded.extend(exception.membership_exceptions.iter().map(PathBuf::as_path));
            }
            inputs.read_folder(&root, &root, paths.scope, &excluded, can_bundle_files)?;
        }
        Ok(inputs)
    }
}

impl SynchronizedInputs {
    fn read_folder(
        &mut self,
        directory: &Path,
        root: &Path,
        scope: &Path,
        excluded: &HashSet<&Path>,
        can_bundle_files: bool,
    ) -> Result<()> {
        let entries = fs::read_dir(directory).map_err(|error| {
            format!(
                "Could not read synchronized Xcode folder {}: {error}",
                directory.display()
            )
        })?;
        for entry in entries {
            let entry = entry?;
            let path = entry.path();
            if entry.file_name().to_string_lossy().starts_with('.')
                || excluded.contains(path.strip_prefix(root)?)
            {
                continue;
            }
            let kind = entry.file_type()?;
            let extension = path.extension().and_then(|part| part.to_str());
            let source = path.strip_prefix(scope)?.to_owned();
            match (kind.is_dir(), kind.is_file(), extension) {
                (true, _, None) => {
                    self.read_folder(&path, root, scope, excluded, can_bundle_files)?;
                }
                (true, _, Some("docc")) => {}
                (true, _, Some("xcassets")) if can_bundle_files => self.catalogs.push(source),
                (_, true, Some("swift")) => self.sources.push(source),
                (_, true, _) if can_bundle_files && super::super::is_font(&path) => {
                    self.fonts.push(source);
                }
                _ => {
                    return Err(format!(
                        "Unsupported synchronized Xcode entry {}. Use target membership to exclude it, or add supported resources with explicit build phases.",
                        path.display()
                    )
                    .into());
                }
            }
        }
        Ok(())
    }
}

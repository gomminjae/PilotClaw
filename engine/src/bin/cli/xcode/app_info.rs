use super::*;
use std::io::Write;
use std::process::Stdio;

const API_KEY: &str = "API_BASE_URL";
const PLIST_SETTING: &str = "INFOPLIST_FILE";

pub(super) fn api_plist(
    input: &InputProject,
    target: &Object,
    scope: &Path,
) -> Result<Option<Vec<u8>>> {
    let project = &input.model;
    let config = project.configuration(target, None)?;
    let config_name = config.and_then(|config| config.name.as_deref());
    let project_config =
        project.configuration(project.object(&project.root_object)?, config_name)?;
    let native_settings = project.build_settings(target)?;
    let configured_path = native_settings.string(PLIST_SETTING);
    let has_xcconfig = [config, project_config]
        .into_iter()
        .flatten()
        .any(|config| config.base_configuration_reference.is_some());
    let resolve_path = configured_path.is_some_and(|path| path.contains('$'))
        || configured_path.is_none() && has_xcconfig;
    let resolved = resolve_path
        .then(|| resolved_build_settings(input, target, config_name))
        .transpose()?;
    let path = match &resolved {
        Some(settings) => settings.get(PLIST_SETTING).map(String::as_str),
        None => configured_path,
    };
    let Some(path) = path.filter(|path| !path.is_empty()) else {
        return Ok(None);
    };
    let path = input.root.join(path);
    let path = match path.canonicalize() {
        Ok(path) => path,
        Err(error) if error.kind() == std::io::ErrorKind::NotFound => return Ok(None),
        Err(error) => return Err(error.into()),
    };
    if !path.starts_with(scope) || !path.is_file() {
        return Err(
            "The Xcode Info.plist must be a file inside the selected project or workspace.".into(),
        );
    }

    let kind = Command::new("/usr/bin/plutil")
        .args(["-type", API_KEY, "--"])
        .arg(&path)
        .output()?;
    if !kind.status.success() {
        checked(
            Command::new("/usr/bin/plutil")
                .arg("-lint")
                .arg("--")
                .arg(&path)
                .output()?,
            "Reading the Xcode Info.plist",
        )?;
        return Ok(None);
    }
    if String::from_utf8(kind.stdout)?.trim() != "string" {
        return Err("Info.plist API_BASE_URL must be a string.".into());
    }
    let raw = checked(
        Command::new("/usr/bin/plutil")
            .args(["-extract", API_KEY, "raw", "-n", "-o", "-", "--"])
            .arg(&path)
            .output()?,
        "Reading API_BASE_URL from the Xcode Info.plist",
    )?;
    let url = if raw.contains('$') {
        let resolved = match resolved {
            Some(settings) => settings,
            None => resolved_build_settings(input, target, config_name)?,
        };
        expand(&raw, &resolved)?
    } else {
        raw
    };

    let url = url.trim();
    let Some((scheme, authority)) = url.split_once("://") else {
        return Err(invalid_url());
    };
    let authority = authority.split('/').next().unwrap_or_default();
    if !matches!(scheme.to_ascii_lowercase().as_str(), "http" | "https")
        || authority.is_empty()
        || authority.contains('@')
        || url.contains(['?', '#', '\\', '$'])
        || url.chars().any(char::is_whitespace)
        || url.chars().any(char::is_control)
    {
        return Err(invalid_url());
    }

    // Publish only the client API address. The remaining Xcode settings and
    // Info.plist entries may include values unrelated to a public preview.
    let data = serde_json::to_vec(&BTreeMap::from([(API_KEY, url)]))?;
    let mut plutil = Command::new("/usr/bin/plutil")
        .args(["-convert", "xml1", "-o", "-", "--", "-"])
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .spawn()?;
    plutil
        .stdin
        .take()
        .ok_or("Could not open plutil input.")?
        .write_all(&data)?;
    let output = plutil.wait_with_output()?;
    checked(output, "Preparing the browser Info.plist").map(|xml| Some(xml.into_bytes()))
}

fn invalid_url() -> Box<dyn std::error::Error> {
    "Info.plist API_BASE_URL must resolve to an HTTP(S) address without credentials, a query, or a fragment.".into()
}

fn resolved_build_settings(
    input: &InputProject,
    target: &Object,
    config_name: Option<&str>,
) -> Result<BTreeMap<String, String>> {
    #[derive(Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Settings {
        target: String,
        build_settings: BTreeMap<String, String>,
    }

    let target = target.name.as_deref().ok_or("Missing Xcode target name.")?;
    let mut command = Command::new("/usr/bin/xcodebuild");
    command.arg("-project").arg(&input.bundle).args([
        "-target",
        target,
        "-sdk",
        "iphoneos",
        "-showBuildSettings",
        "-json",
        "-disableAutomaticPackageResolution",
        "-skipPackageUpdates",
    ]);
    if let Some(name) = config_name {
        command.args(["-configuration", name]);
    }
    let output = command.output()?;
    // Build settings can contain local credentials. Never include Xcode's raw
    // standard output or errors in a preview diagnostic.
    if !output.status.success() {
        return Err(format!("Xcode could not resolve the build configuration for {target:?}. Check the target's Info.plist, xcconfig includes, and locally resolved packages.").into());
    }
    let configurations: Vec<Settings> = serde_json::from_slice(&output.stdout)
        .map_err(|_| "Xcode did not return a readable build configuration.")?;
    configurations
        .into_iter()
        .find(|entry| entry.target == target)
        .map(|entry| entry.build_settings)
        .ok_or_else(|| format!("Xcode did not return build settings for {target:?}.").into())
}

fn expand(value: &str, settings: &BTreeMap<String, String>) -> Result<String> {
    let mut output = String::new();
    let mut remaining = value;
    while let Some((text, variable)) = remaining.split_once('$') {
        output.push_str(text);
        let (variable, closing) = if let Some(term) = variable.strip_prefix('(') {
            (term, ')')
        } else if let Some(term) = variable.strip_prefix('{') {
            (term, '}')
        } else {
            return Err(invalid_url());
        };
        let Some((key, rest)) = variable.split_once(closing) else {
            return Err(invalid_url());
        };
        let entry = settings.get(key).filter(|entry| !entry.is_empty()).ok_or(
            "Info.plist API_BASE_URL contains a build setting that Xcode did not resolve.",
        )?;
        output.push_str(entry);
        remaining = rest;
    }
    output.push_str(remaining);
    Ok(output)
}

pub(crate) fn get_workspace_root() -> String {
    let x = std::env!("CARGO_MANIFEST_DIR");
    let p = std::path::Path::new(x).parent().unwrap().parent().unwrap().parent().unwrap();
    p.to_str().unwrap().to_string()
}

pub(crate) fn get_cdrm_root() -> String {
    let x = std::env!("CDRM_MONOREPO_ROOT");
    x
}

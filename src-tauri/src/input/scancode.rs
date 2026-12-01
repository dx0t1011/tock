use super::Key;
pub(super) fn category(scan: u32, extended: bool) -> Key {
    match (scan, extended) {
        (0x39, _) => Key::Space,
        (0x1c, _) => Key::Enter,
        (0x0e, false) | (0x53, true) => Key::Backspace,
        (0x1d | 0x38, _) | (0x2a | 0x36 | 0x3a, false) | (0x5b | 0x5c, true) => Key::Modifier,
        (0x3b..=0x44 | 0x57 | 0x58 | 0x64..=0x6f, false) => Key::Function,
        _ => Key::Regular,
    }
}
#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn extended_and_keypad_codes() {
        assert_eq!(category(0x53, false), Key::Regular);
        assert_eq!(category(0x53, true), Key::Backspace);
        assert_eq!(category(0x38, true), Key::Modifier);
        assert_eq!(category(0x1c, true), Key::Enter);
        assert_eq!(category(0x57, false), Key::Function);
        assert_eq!(category(0x39, false), Key::Space);
        assert_eq!(category(0x10, false), category(0x11, false));
    }
}

// PureDarwin Phone, Apache-2.0. Ergaenzung zu UTM, siehe NOTICE.
// Text der Bildschirmtastatur als Tastendruecke fuer die Belegung com.apple.keylayout.German des Gasts (im Gast xkb "de(mac_nodeadkeys)", siehe scripts/guest-patches).
#import <Foundation/Foundation.h>

typedef NS_ENUM(NSInteger, PDKeyModifier) { PDPlain, PDShift, PDOption, PDShiftOption };

typedef struct { const char *text; PDKeyModifier modifier; int code; } PDGermanKey;

// Zeichen, Umschalttaste, PS/2-Code (Satz 1). scripts/desktop_shell.py liest diese Tabelle.
static const PDGermanKey PDGermanKeys[] = {
    {"\t", PDPlain, 0x0F}, {"\n", PDPlain, 0x1C}, {" ", PDPlain, 0x39},
    {"a", PDPlain, 0x1E}, {"b", PDPlain, 0x30}, {"c", PDPlain, 0x2E}, {"d", PDPlain, 0x20}, {"e", PDPlain, 0x12},
    {"f", PDPlain, 0x21}, {"g", PDPlain, 0x22}, {"h", PDPlain, 0x23}, {"i", PDPlain, 0x17}, {"j", PDPlain, 0x24},
    {"k", PDPlain, 0x25}, {"l", PDPlain, 0x26}, {"m", PDPlain, 0x32}, {"n", PDPlain, 0x31}, {"o", PDPlain, 0x18},
    {"p", PDPlain, 0x19}, {"q", PDPlain, 0x10}, {"r", PDPlain, 0x13}, {"s", PDPlain, 0x1F}, {"t", PDPlain, 0x14},
    {"u", PDPlain, 0x16}, {"v", PDPlain, 0x2F}, {"w", PDPlain, 0x11}, {"x", PDPlain, 0x2D}, {"y", PDPlain, 0x2C},
    {"z", PDPlain, 0x15}, {"ä", PDPlain, 0x28}, {"ö", PDPlain, 0x27}, {"ü", PDPlain, 0x1A}, {"ß", PDPlain, 0x0C},
    {"1", PDPlain, 0x02}, {"2", PDPlain, 0x03}, {"3", PDPlain, 0x04}, {"4", PDPlain, 0x05}, {"5", PDPlain, 0x06},
    {"6", PDPlain, 0x07}, {"7", PDPlain, 0x08}, {"8", PDPlain, 0x09}, {"9", PDPlain, 0x0A}, {"0", PDPlain, 0x0B},
    {"!", PDShift, 0x02}, {"\"", PDShift, 0x03}, {"§", PDShift, 0x04}, {"$", PDShift, 0x05}, {"%", PDShift, 0x06},
    {"&", PDShift, 0x07}, {"/", PDShift, 0x08}, {"(", PDShift, 0x09}, {")", PDShift, 0x0A}, {"=", PDShift, 0x0B},
    {"?", PDShift, 0x0C}, {"+", PDPlain, 0x1B}, {"*", PDShift, 0x1B}, {"#", PDPlain, 0x2B}, {"'", PDShift, 0x2B},
    {"<", PDPlain, 0x56}, {">", PDShift, 0x56}, {",", PDPlain, 0x33}, {";", PDShift, 0x33}, {".", PDPlain, 0x34},
    {":", PDShift, 0x34}, {"-", PDPlain, 0x35}, {"_", PDShift, 0x35}, {"°", PDShift, 0x29},
    {"@", PDOption, 0x26}, {"[", PDOption, 0x06}, {"]", PDOption, 0x07}, {"|", PDOption, 0x08}, {"{", PDOption, 0x09},
    {"}", PDOption, 0x0A}, {"€", PDOption, 0x12}, {"\\", PDShiftOption, 0x08},
    {"~", PDOption, 0x31}, {"^", PDPlain, 0x29}, {"`", PDShift, 0x0D}, {"´", PDPlain, 0x0D},
    // iOS setzt beim Tippen von selbst typografische Zeichen ein
    {"„", PDShift, 0x03}, {"“", PDShift, 0x03}, {"”", PDShift, 0x03}, {"‚", PDShift, 0x2B}, {"‘", PDShift, 0x2B},
    {"’", PDShift, 0x2B}, {"–", PDPlain, 0x35}, {"—", PDPlain, 0x35},
};

/// Tippt ein Zeichen. NO heisst: nicht zustaendig, UTM soll selbst abbilden.
static inline BOOL PDTypeGerman(NSString *text, void (^up)(NSInteger), void (^down)(NSInteger)) {
    if (![NSUserDefaults.standardUserDefaults boolForKey:@"PDGermanGuest"]) {
        return NO;
    }
    NSString *lower = text.lowercaseString;
    for (size_t i = 0; i < sizeof(PDGermanKeys) / sizeof(PDGermanKeys[0]); i++) {
        PDGermanKey key = PDGermanKeys[i];
        NSString *entry = @(key.text);
        if (![entry isEqualToString:lower]) {
            continue;
        }
        NSInteger kind = key.modifier;
        BOOL shift = kind == PDShift || kind == PDShiftOption || ![lower isEqualToString:text];
        BOOL option = kind == PDOption || kind == PDShiftOption;
        if (shift) { down(0x2A); }
        if (option) { down(0xE038); }
        down(key.code);
        [NSThread sleepForTimeInterval:0.05];
        up(key.code);
        if (option) { up(0xE038); }
        if (shift) { up(0x2A); }
        return YES;
    }
    return NO;
}

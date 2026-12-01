#import <AppKit/AppKit.h>
#import <Carbon/Carbon.h>
#import <CoreAudio/CoreAudio.h>

// A running default microphone also covers calls after the user switches apps.
static bool microphone_running(void) {
    {
        AudioObjectPropertyAddress list = {kAudioHardwarePropertyProcessObjectList,
            kAudioObjectPropertyScopeGlobal, kAudioObjectPropertyElementMain};
        AudioObjectPropertyAddress input = {kAudioProcessPropertyIsRunningInput,
            kAudioObjectPropertyScopeGlobal, kAudioObjectPropertyElementMain};
        if (!AudioObjectHasProperty(kAudioObjectSystemObject, &list)) return false;
        UInt32 size = 0;
        if (AudioObjectGetPropertyDataSize(kAudioObjectSystemObject, &list, 0, NULL, &size) != noErr || !size)
            return false;
        NSMutableData *data = [NSMutableData dataWithLength:size];
        if (AudioObjectGetPropertyData(kAudioObjectSystemObject, &list, 0, NULL, &size, data.mutableBytes) != noErr)
            return false;
        AudioObjectID *objects = data.mutableBytes;
        for (UInt32 i = 0; i < size / sizeof(*objects); ++i) {
            UInt32 value = 0, length = sizeof(value);
            if (AudioObjectGetPropertyData(objects[i], &input, 0, NULL, &length, &value) == noErr && value)
                return true;
        }
    }
    return false;
}

bool tock_context(char *app, size_t capacity) {
    @autoreleasepool {
        if (IsSecureEventInputEnabled()) return true;
        NSString *identifier = NSWorkspace.sharedWorkspace.frontmostApplication.bundleIdentifier;
        if (identifier) [identifier getCString:app maxLength:capacity encoding:NSUTF8StringEncoding];
        if (microphone_running()) return true;
        CGDirectDisplayID displays[32];
        uint32_t count = 0;
        if (CGGetOnlineDisplayList(32, displays, &count) == kCGErrorSuccess)
            for (uint32_t i = 0; i < count; ++i)
                if (CGDisplayIsInMirrorSet(displays[i])) return true;
        return false;
    }
}

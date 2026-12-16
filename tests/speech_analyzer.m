// Exercise the shipped Objective-C interface with the same 160 ms buffer
// size as K. No permissions, audio devices, model downloads or chat jobs.
#import <AVFoundation/AVFoundation.h>
#import <Foundation/Foundation.h>
#import <dlfcn.h>

@protocol Transcript
@property (readonly) id<Transcript> bestTranscription;
@property (readonly) NSString *formattedString;
@property (readonly) BOOL isFinal;
@end

@protocol LocalRequest
- (instancetype)initWithLocale:(NSLocale *)locale;
- (void)appendAudioPCMBuffer:(AVAudioPCMBuffer *)pcm;
- (void)endAudio;
- (void)cancel;
- (id<Transcript>)takeResult;
@property (readonly) NSInteger state;
@end

static double seconds(void) { return NSProcessInfo.processInfo.systemUptime; }
static void waitForResult(void) {
    @autoreleasepool {
        [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.02]];
    }
}

static BOOL verify(NSString *language, NSString *expected, NSURL *dir) {
    Class bridge = NSClassFromString(@"KgameSpeechAnalyzer");
    NSLocale *locale = [NSLocale localeWithLocaleIdentifier:language];
    id<LocalRequest> request = [(id<LocalRequest>)[bridge alloc] initWithLocale:locale];
    double deadline = seconds() + 8;
    while (request && !request.state && seconds() < deadline) waitForResult();
    if (request.state != 1) {
        fprintf(stderr, "%s on-device model unavailable\n", language.UTF8String);
        [request cancel];
        return NO;
    }

    NSURL *url = [dir URLByAppendingPathComponent:[language stringByAppendingString:@".caf"]];
    NSError *error = nil;
    AVAudioFile *file = [[AVAudioFile alloc] initForReading:url error:&error];
    if (!file) { [request cancel]; return NO; }
    AVAudioFrameCount count = (AVAudioFrameCount)(file.processingFormat.sampleRate * 0.16);
    AVAudioPCMBuffer *pcm = [[AVAudioPCMBuffer alloc] initWithPCMFormat:file.processingFormat frameCapacity:count];
    unsigned buffers = 0;
    BOOL preview = NO;
    while (file.framePosition < file.length) {
        if (![file readIntoBuffer:pcm error:&error] || !pcm.frameLength) { [request cancel]; return NO; }
        [request appendAudioPCMBuffer:pcm];
        buffers++;
        waitForResult();
        waitForResult();
        id<Transcript> result = [request takeResult];
        if (result.isFinal) { [request cancel]; return NO; }
        if (result.formattedString.length) preview = YES;
    }
    // Hands-free detection needs a nonempty preview before it can stop
    // on a pause. Append quiet input until a provisional result arrives.
    pcm.frameLength = count;
    for (int i = 0; i < pcm.format.channelCount; i++) memset(pcm.floatChannelData[i], 0, count * sizeof(float));
    for (int i = 0; !preview && i < 20; i++) {
        [request appendAudioPCMBuffer:pcm];
        for (int j = 0; j < 8; j++) waitForResult();
        id<Transcript> result = [request takeResult];
        if (result.isFinal) { [request cancel]; return NO; }
        if (result.formattedString.length) preview = YES;
    }
    if (!preview) { [request cancel]; return NO; }
    [request endAudio];
    deadline = seconds() + 8;
    while (request.state == 1 && seconds() < deadline) {
        id<Transcript> result = [request takeResult];
        if (result.isFinal) {
            NSString *text = result.bestTranscription.formattedString;
            NSString *clean = [[text.lowercaseString componentsSeparatedByCharactersInSet:
                NSCharacterSet.alphanumericCharacterSet.invertedSet] componentsJoinedByString:@""];
            if (![clean isEqualToString:expected] || [request takeResult]) {
                fprintf(stderr, "%s unexpected transcript: %s\n", language.UTF8String, text.UTF8String);
                return NO;
            }
            printf("PASS %s %u PCM buffers -> %s\n", language.UTF8String, buffers, text.UTF8String);
            return YES;
        }
        waitForResult();
    }
    [request cancel];
    return NO;
}

int main(int argc, char **argv) {
    @autoreleasepool {
        if (argc != 3 || !dlopen(argv[1], RTLD_NOW | RTLD_LOCAL)) return 1;
        NSURL *dir = [NSURL fileURLWithPath:[NSString stringWithUTF8String:argv[2]] isDirectory:YES];
        Class bridge = NSClassFromString(@"KgameSpeechAnalyzer");
        id<LocalRequest> cancelled = [(id<LocalRequest>)[bridge alloc] initWithLocale:
            [NSLocale localeWithLocaleIdentifier:@"zh-CN"]];
        [cancelled cancel];
        BOOL zh = verify(@"zh-CN", @"请回答天空是什么颜色", dir);
        BOOL en = verify(@"en-US", @"hellothisisatestofvoicechat", dir);
        if (cancelled.state != 4 || [cancelled takeResult]) return 1;
        puts("PASS cancelled analyzer published no late results");
        return zh && en ? 0 : 1;
    }
}

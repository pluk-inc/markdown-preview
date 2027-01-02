#import "page.h"
#include <spawn.h>
#include <sys/wait.h>

extern char **environ;

static NSString *folded(NSString *text) { return [text.lowercaseString stringByReplacingOccurrencesOfString:@"ς" withString:@"σ"]; }

static NSString *slug(NSString *title) {
    static NSCharacterSet *spaces, *letters;
    if (!letters) {
        NSMutableCharacterSet *gaps = [NSMutableCharacterSet characterSetWithRange:NSMakeRange(0x09, 5)];
        [gaps addCharactersInRange:NSMakeRange(0x2000, 11)];
        [gaps addCharactersInString:@" \u00a0\u1680\u2028\u2029\u202f\u205f\u3000\ufeff"];
        spaces = gaps;
        NSMutableCharacterSet *kept = [NSCharacterSet.nonBaseCharacterSet.invertedSet mutableCopy];
        [kept formIntersectionWithCharacterSet:NSCharacterSet.alphanumericCharacterSet];
        [kept addCharactersInString:@"_-"];
        letters = kept;
    }
    NSString *text = [folded(title) stringByTrimmingCharactersInSet:spaces];
    text = [[text componentsSeparatedByCharactersInSet:spaces] componentsJoinedByString:@"-"];
    return [[text componentsSeparatedByCharactersInSet:letters.invertedSet] componentsJoinedByString:@""];
}

static long heading_named(void *core, NSString *wanted) {
    long count = 0;
    const unsigned char *titles;
    const mdcore_heading *headings = mdcore_outline(core, &count, &titles);
    NSMutableDictionary<NSString *, NSNumber *> *seen = [NSMutableDictionary dictionary];
    for (long i = 0; i < count; i++) {
        NSString *title = [[NSString alloc] initWithBytes:titles + headings[i].title_start
            length:(NSUInteger)(headings[i].title_end - headings[i].title_start) encoding:NSUTF8StringEncoding];
        NSString *base = slug(title ?: @""), *name = base;
        int number = seen[base].intValue;
        while (seen[name]) name = [NSString stringWithFormat:@"%@-%d", base, ++number];
        if (name != base) seen[base] = @(number);
        seen[name] = @0;
        if ([name isEqualToString:wanted]) return i;
    }
    return -1;
}

bool place_named(void *core, NSString *fragment, double *y) {
    NSString *name = fragment.stringByRemovingPercentEncoding ?: fragment;
    *y = -1e9;
    if (name.length == 0) return true;
    NSData *bytes = [name dataUsingEncoding:NSUTF8StringEncoding];
    if (mdcore_anchor_top(core, bytes.bytes, (long)bytes.length, y)) return true;
    long heading = heading_named(core, folded(name));
    if (heading >= 0) return mdcore_heading_top(core, heading, y);
    *y = -1e9;
    return [folded(name) isEqualToString:@"top"];
}

LinkKind link_kind(NSString *target, NSString *folder, NSString **file, NSString **fragment) {
    NSString *low = target.lowercaseString;
    for (NSString *scheme in @[@"https://", @"http://", @"mailto:"]) {
        if ([low hasPrefix:scheme]) return LINK_WEB;
    }
    if ([low rangeOfString:@"^([a-z][a-z0-9+.-]*:|//)" options:NSRegularExpressionSearch].location != NSNotFound) return LINK_NONE;
    NSRange mark = [target rangeOfString:@"#"];
    *fragment = mark.location == NSNotFound ? @"" : [target substringFromIndex:mark.location + 1];
    NSString *name = mark.location == NSNotFound ? target : [target substringToIndex:mark.location];
    if (name.length == 0) return LINK_PLACE;
    *file = file_of(name, folder);
    NSSet *types = [NSSet setWithArray:@[@"md", @"markdown", @"mdown", @"mkdn", @"mkd", @"mdx"]];
    BOOL directory = NO;
    bool there = [NSFileManager.defaultManager fileExistsAtPath:*file isDirectory:&directory];
    return there && !directory && [types containsObject:(*file).pathExtension.lowercaseString] ? LINK_FILE : LINK_NONE;
}

static pid_t run_rex(const char *verb, const char *second, const char *third) {
    const char *folder = getenv("REX_BIN_DIR"), *server = getenv("MARKDOWN_REX_SERVER");
    NSString *program = folder ? [@(folder) stringByAppendingPathComponent:@"rex"] : server ? @(server) : nil;
    const char *words[] = {"rex", verb, second, third, NULL};
    pid_t pid;
    return program && posix_spawn(&pid, program.fileSystemRepresentation, NULL, NULL, (char **)words, environ) == 0 ? pid : 0;
}

static bool succeeded(pid_t pid) {
    int status = 0;
    pid_t ended = 0;
    for (int i = 0; i < 200 && (ended = waitpid(pid, &status, WNOHANG)) == 0; i++) usleep(10000);
    return ended == 0 || (ended == pid && status == 0);
}

void close_block(void) {
    const char *block = getenv("REX_BLOCK");
    if (block) run_rex("block", "close", block);
}

bool open_web(NSString *address) {
    if (!getenv("REX_BLOCK")) {
        NSURL *url = [NSURL URLWithString:address];
        return url && [NSWorkspace.sharedWorkspace openURL:url];
    }
    void (*before)(int) = signal(SIGCHLD, SIG_DFL);
    pid_t pid = run_rex("open", address.UTF8String, NULL);
    bool opened = pid && succeeded(pid);
    signal(SIGCHLD, before);
    return opened;
}

#import <libproc.h>
#import "page.h"
#include <fcntl.h>
#include <mach-o/dyld.h>
#include <poll.h>
#include <signal.h>
#include <spawn.h>
#include <sys/wait.h>

extern char **environ;

static int send_fd = -1;
static NSMutableDictionary<NSString *, NSMutableDictionary *> *blocks;
static NSString *endpoint, *state;

static void send_message(NSDictionary *message) {
    NSMutableData *line = [[NSJSONSerialization dataWithJSONObject:message options:NSJSONWritingWithoutEscapingSlashes error:nil] mutableCopy];
    [line appendBytes:"\n" length:1];
    if (!write_all(send_fd, line.bytes, line.length)) exit(1);
}

static void reply(NSDictionary *message, NSDictionary *result) {
    if (message[@"id"]) send_message(@{@"type": @"reply", @"id": message[@"id"], @"result": result});
}

static void refuse(NSDictionary *message, NSString *code, NSString *text) {
    send_message(@{@"type": @"reply", @"id": message[@"id"], @"error": @{@"code": code, @"message": text}});
}

static NSDictionary *creator(void) {
    NSString *title = @"Markdown", *text = @"Shows a Markdown file as a page.";
    return @{
        @"name": @"sh.pluk.markdown", @"title": title, @"description": text,
        @"flavors": @[@{
            @"name": @"page", @"title": title, @"description": text, @"ui": @[@"terminal"],
            @"open": @[@{@"types": @[@"text/markdown"]}],
            @"options_schema": @{@"type": @"object", @"properties": @{
                @"path": @{@"type": @"string", @"description": @"The absolute path of the file to show."}}},
        }],
        @"api": @{@"methods": @{@"open": @{
            @"description": @"Shows the item at index. Declines what is not a file.",
            @"input_schema": @{@"type": @"object", @"required": @[@"items"], @"properties": @{
                @"items": @{@"type": @"array", @"items": @{@"type": @"object"}}, @"index": @{@"type": @"integer"}}},
        }}},
    };
}

static NSString *saved_path(NSString *block) {
    return [state stringByAppendingPathComponent:[block componentsSeparatedByString:@":"].lastObject.lastPathComponent];
}

static NSString *saved_file(NSString *block) {
    return [NSString stringWithContentsOfFile:saved_path(block) encoding:NSUTF8StringEncoding error:nil];
}

static pid_t start_page(NSDictionary *message, NSString *block, NSString *file, int *control) {
    int link[2];
    if (pipe(link) != 0) return -1;
    NSDictionary *size = message[@"size"];
    NSArray<NSString *> *words = @[@"markdown-rex", @"--rex-page", endpoint, message[@"token"],
        [size[@"columns"] stringValue], [size[@"rows"] stringValue], [size[@"cell_width"] stringValue],
        [size[@"cell_height"] stringValue], file ?: @""];
    const char *list[10] = {0};
    for (NSUInteger i = 0; i < words.count; i++) list[i] = words[i].UTF8String;
    posix_spawn_file_actions_t actions;
    posix_spawn_file_actions_init(&actions);
    posix_spawn_file_actions_adddup2(&actions, link[0], STDIN_FILENO);
    posix_spawn_file_actions_addinherit_np(&actions, STDERR_FILENO);
    posix_spawnattr_t attributes;
    posix_spawnattr_init(&attributes);
    posix_spawnattr_setflags(&attributes, POSIX_SPAWN_CLOEXEC_DEFAULT);
    setenv("REX_BLOCK", block.UTF8String, 1);
    setenv("MARKDOWN_REX_STATE", saved_path(block).fileSystemRepresentation ?: "", 1);
    char server[PROC_PIDPATHINFO_MAXSIZE];
    if (proc_pidpath(getppid(), server, sizeof server) > 0) setenv("MARKDOWN_REX_SERVER", server, 1);
    char program[PATH_MAX];
    uint32_t room = sizeof program;
    pid_t pid = -1;
    if (_NSGetExecutablePath(program, &room) != 0 || posix_spawn(&pid, program, &actions, &attributes, (char **)list, environ) != 0) pid = -1;
    posix_spawn_file_actions_destroy(&actions);
    posix_spawnattr_destroy(&attributes);
    close(link[0]);
    if (pid < 0) close(link[1]);
    else *control = link[1];
    return pid;
}

static void end_page(NSString *block, bool canceled) {
    NSMutableDictionary *page = blocks[block];
    if (!page[@"pid"]) return;
    pid_t pid = [page[@"pid"] intValue];
    kill(pid, SIGTERM);
    close([page[@"control"] intValue]);
    for (int i = 0; waitpid(pid, NULL, WNOHANG) == 0; i++) {
        if (i == 30) kill(pid, SIGKILL);
        usleep(10000);
    }
    [page removeObjectForKey:@"pid"];
    send_message(@{@"type": @"data.closed", @"block_id": block, @"stream_id": page[@"stream"], @"count": @0,
                   @"code": canceled ? @1 : @0, @"message": canceled ? @"canceled" : @"EOF", @"terminal_result": @"failed"});
}

static void open_terminal(NSDictionary *message, NSString *block) {
    NSMutableDictionary *page = blocks[block];
    end_page(block, true);
    int control = -1;
    pid_t pid = page ? start_page(message, block, saved_file(block) ?: page[@"path"], &control) : -1;
    if (pid < 0) { refuse(message, @"internal", @"The page did not start."); return; }
    page[@"pid"] = @(pid);
    page[@"control"] = @(control);
    page[@"stream"] = message[@"stream_id"];
    reply(message, @{});
}

static void open_file(NSDictionary *message, NSString *block) {
    NSMutableDictionary *page = blocks[block];
    if (!page || ![message[@"method"] isEqual:@"open"]) { refuse(message, @"not_found", @"There is no such method."); return; }
    NSArray<NSDictionary *> *items = message[@"args"][@"items"];
    NSUInteger index = [message[@"args"][@"index"] unsignedIntegerValue];
    NSDictionary *item = [items isKindOfClass:NSArray.class] && index < items.count ? items[index] : nil;
    NSString *file = [item[@"kind"] isEqual:@"file"] ? item[@"path"] : nil;
    if (!file) { reply(message, @{@"declined": @YES}); return; }
    page[@"path"] = file;
    [file writeToFile:saved_path(block) atomically:YES encoding:NSUTF8StringEncoding error:nil];
    if (page[@"pid"]) {
        const char *name = file.fileSystemRepresentation;
        write_all([page[@"control"] intValue], name, strlen(name) + 1);
    }
    reply(message, @{});
}

static bool handle(NSDictionary *message) {
    NSString *type = message[@"type"], *block = message[@"block_id"];
    if ([type isEqual:@"hello"]) {
        endpoint = message[@"data_endpoint"];
        state = message[@"state_dir"];
        if (state) [NSFileManager.defaultManager createDirectoryAtPath:state withIntermediateDirectories:YES attributes:nil error:nil];
        send_message(@{@"type": @"welcome", @"api_revision": message[@"api_revision"], @"version": @"0.1.0", @"creators": @[creator()]});
    } else if ([type isEqual:@"shutdown"]) {
        for (NSString *each in blocks.allKeys) end_page(each, true);
        send_message(@{@"type": @"bye", @"reason": @"shutdown"});
        return false;
    } else if ([type isEqual:@"block.event"]) {
        send_message(@{@"type": @"ack", @"block_id": block, @"seq": message[@"seq"]});
    } else if ([type isEqual:@"data.cancel"]) {
        if ([blocks[block][@"stream"] isEqual:message[@"stream_id"]]) end_page(block, true);
    } else if ([type isEqual:@"terminal.open"]) {
        open_terminal(message, block);
    } else if ([type isEqual:@"block.call"]) {
        open_file(message, block);
    } else if ([type isEqual:@"block.create"] || [type isEqual:@"block.restore"]) {
        NSString *file = message[@"options"][@"path"];
        blocks[block] = [NSMutableDictionary dictionary];
        if (file) blocks[block][@"path"] = file.stringByExpandingTildeInPath;
        reply(message, @{});
    } else if ([type isEqual:@"block.close"]) {
        end_page(block, true);
        [blocks removeObjectForKey:block];
        [NSFileManager.defaultManager removeItemAtPath:saved_path(block) error:nil];
        [NSFileManager.defaultManager removeItemAtPath:[saved_path(block) stringByAppendingString:@".place"] error:nil];
        reply(message, @{});
    } else {
        reply(message, @{});
    }
    return true;
}

static void on_child(int number) { wake_up(); }

static void end_finished(void) {
    char skipped[64];
    while (read(wake[0], skipped, sizeof skipped) == sizeof skipped) {}
    for (NSString *block in blocks.allKeys) {
        NSNumber *pid = blocks[block][@"pid"];
        if (pid && waitpid(pid.intValue, NULL, WNOHANG) != 0) end_page(block, false);
    }
}

int run_plugin(void) {
    int receive = -1;
    const char *pipes = getenv("REX_PLUGIN_PIPES");
    if (!pipes || sscanf(pipes, "%d,%d", &receive, &send_fd) != 2) {
        fprintf(stderr, "markdown-rex: --rex-plugin is for Rex Server 1.1 or later\n");
        return 1;
    }
    signal(SIGPIPE, SIG_IGN);
    sigaction(SIGCHLD, &(struct sigaction){.sa_handler = on_child}, NULL);
    blocks = [NSMutableDictionary dictionary];
    NSMutableData *buffer = [NSMutableData data];
    while (true) {
        @autoreleasepool {
            struct pollfd ready[2] = {{receive, POLLIN, 0}, {wake[0], POLLIN, 0}};
            if (poll(ready, 2, -1) < 0) continue;
            if (ready[1].revents) end_finished();
            if (!ready[0].revents) continue;
            char part[65536];
            ssize_t n = read(receive, part, sizeof part);
            if (n <= 0) break;
            [buffer appendBytes:part length:(NSUInteger)n];
            const char *end;
            while ((end = memchr(buffer.bytes, '\n', buffer.length))) {
                NSUInteger length = (NSUInteger)(end - (const char *)buffer.bytes);
                NSDictionary *message = [NSJSONSerialization JSONObjectWithData:[buffer subdataWithRange:NSMakeRange(0, length)] options:0 error:nil];
                [buffer replaceBytesInRange:NSMakeRange(0, length + 1) withBytes:NULL length:0];
                if ([message isKindOfClass:NSDictionary.class] && !handle(message)) return 0;
            }
        }
    }
    for (NSMutableDictionary *page in blocks.allValues) {
        if (page[@"pid"]) kill([page[@"pid"] intValue], SIGTERM);
    }
    return 0;
}

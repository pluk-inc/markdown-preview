#import "page.h"
#include <fcntl.h>
#include <poll.h>
#include <signal.h>
#include <sys/ioctl.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <termios.h>

int wake[2] = {-1, -1};
volatile sig_atomic_t resized = 1, stopping;

static int in_fd = STDIN_FILENO, out_fd = STDOUT_FILENO;
static bool block, started, pixels;
static struct winsize block_size;
static struct termios saved_mode;
static NSMutableData *out, *frames;

double now_ms(void) { return clock_gettime_nsec_np(CLOCK_UPTIME_RAW) / 1e6; }

void wake_up(void) { write(wake[1], "", 1); }

void post(NSMutableArray *queue, id item) {
    @synchronized(queue) { [queue addObject:item]; }
    wake_up();
}

NSArray *take(NSMutableArray *queue, NSUInteger most) {
    @synchronized(queue) {
        NSRange range = NSMakeRange(0, MIN(most, queue.count));
        NSArray *list = [queue subarrayWithRange:range];
        [queue removeObjectsInRange:range];
        return list;
    }
}

bool mouse_in_pixels(void) { return pixels; }
bool in_block(void) { return block; }
int input_fd(void) { return in_fd; }

static uint32_t word(const uint8_t *b) { return (uint32_t)b[0] << 24 | (uint32_t)b[1] << 16 | (uint32_t)b[2] << 8 | b[3]; }

static struct winsize size_of(uint32_t columns, uint32_t lines, uint32_t width, uint32_t height) {
    return (struct winsize){.ws_col = (unsigned short)columns, .ws_row = (unsigned short)lines,
                            .ws_xpixel = (unsigned short)(columns * width), .ws_ypixel = (unsigned short)(lines * height)};
}

bool open_tty(void) { return isatty(STDIN_FILENO) && isatty(STDOUT_FILENO); }

bool open_block(char **words) {
    struct sockaddr_un address = {.sun_family = AF_UNIX};
    if (strlcpy(address.sun_path, words[0], sizeof address.sun_path) >= sizeof address.sun_path) return false;
    NSString *text = [[@(words[1]) stringByReplacingOccurrencesOfString:@"-" withString:@"+"] stringByReplacingOccurrencesOfString:@"_" withString:@"/"];
    while (text.length % 4) text = [text stringByAppendingString:@"="];
    NSData *token = [[NSData alloc] initWithBase64EncodedString:text options:0];
    int fd = socket(AF_UNIX, SOCK_STREAM, 0);
    if (token.length != 16 || fd < 0 || connect(fd, (struct sockaddr *)&address, sizeof address) != 0) return false;
    signal(SIGPIPE, SIG_IGN);
    uint8_t first[17] = {1};
    memcpy(first + 1, token.bytes, 16);
    if (!write_all(fd, first, sizeof first)) return false;
    block_size = size_of((uint32_t)atoi(words[2]), (uint32_t)atoi(words[3]), (uint32_t)atoi(words[4]), (uint32_t)atoi(words[5]));
    frames = [NSMutableData data];
    block = true;
    in_fd = out_fd = fd;
    return true;
}

static ssize_t read_frames(void *bytes, size_t room) {
    uint8_t part[16384];
    ssize_t n = read(in_fd, part, sizeof part);
    if (n <= 0) return -1;
    [frames appendBytes:part length:(NSUInteger)n];
    size_t used = 0, at = 0;
    const uint8_t *all = frames.bytes;
    while (frames.length - at >= 5) {
        size_t length = word(all + at + 1);
        if (frames.length - at - 5 < length) break;
        const uint8_t *payload = all + at + 5;
        if (all[at] == 1) {
            size_t kept = MIN(length, room - used);
            memcpy((char *)bytes + used, payload, kept);
            used += kept;
        } else if (all[at] == 2 && length == 16) {
            block_size = size_of(word(payload), word(payload + 4), word(payload + 8), word(payload + 12));
            resized = 1;
        }
        at += 5 + length;
    }
    [frames replaceBytesInRange:NSMakeRange(0, at) withBytes:NULL length:0];
    return (ssize_t)used;
}

ssize_t read_input(void *bytes, size_t room) {
    if (block) return read_frames(bytes, room);
    ssize_t n = read(in_fd, bytes, room);
    return n > 0 ? n : -1;
}

bool write_all(int fd, const void *bytes, size_t length) {
    const char *next = bytes;
    while (length > 0) {
        ssize_t n = write(fd, next, length);
        if (n < 0 && errno == EINTR && !stopping) continue;
        if (n < 0 && errno == EAGAIN) { poll(&(struct pollfd){fd, POLLOUT, 0}, 1, 100); continue; }
        if (n <= 0) return false;
        next += n;
        length -= (size_t)n;
    }
    return true;
}

void emit_bytes(const char *bytes, int length) {
    if (!out) out = [NSMutableData data];
    [out appendBytes:bytes length:(NSUInteger)length];
}

void emit(NSString *format, ...) {
    va_list list;
    va_start(list, format);
    NSString *text = [[NSString alloc] initWithFormat:format arguments:list];
    va_end(list);
    const char *bytes = text.UTF8String;
    emit_bytes(bytes, (int)strlen(bytes));
}

size_t flush_out(void) {
    size_t length = out.length;
    write_all(out_fd, out.bytes, length);
    out.length = 0;
    return length;
}

static void on_signal(int number) {
    if (number == SIGWINCH) resized = 1;
    else stopping = 1;
    wake_up();
}

static Theme asked;

static void ask_theme(void) {
    asked = (Theme){.color = {0.12, 0.12, 0.12}, .text = {-1, 0, 0}};
    emit(@"\x1b]10;?\x1b\\\x1b]11;?\x1b\\");
    for (int i = 1; i < 7; i++) emit(@"\x1b]4;%d;?\x1b\\", i);
    emit(@"\x1b[c");
    flush_out();
}

void settle_theme(Theme *theme) {
    theme->dark = 0.2126 * theme->color.r + 0.7152 * theme->color.g + 0.0722 * theme->color.b < 0.5;
    if (theme->text.r < 0) theme->text = theme->dark ? (Rgb){0.9, 0.9, 0.9} : (Rgb){0.12, 0.12, 0.12};
}

static void take_color(const char *sequence) {
    unsigned number, r, g, b;
    bool entry = sscanf(sequence, "\x1b]4;%u;rgb:%4x/%4x/%4x", &number, &r, &g, &b) == 4;
    if (!entry && sscanf(sequence, "\x1b]%u;rgb:%4x/%4x/%4x", &number, &r, &g, &b) != 4) return;
    Rgb color = {r / 65535.0, g / 65535.0, b / 65535.0};
    if (entry && number >= 1 && number <= 6) {
        asked.palette[number] = color;
        asked.entries |= 1u << number;
    } else if (!entry && number == 10) asked.text = color;
    else if (!entry && number == 11) asked.color = color;
}

bool take_answer(const char *sequence, Theme *theme) {
    unsigned mode, value;
    char last = 0;
    if (sequence[1] == ']') {
        take_color(sequence);
    } else if (strncmp(sequence, "\x1b[?997;", 7) == 0) {
        ask_theme();
    } else if (sscanf(sequence, "\x1b[?%u;%u$%c", &mode, &value, &last) == 3 && last == 'y') {
        pixels = mode == 1016 && (value == 1 || value == 2);
        if (pixels) emit(@"\x1b[?1016h");
    } else if (strncmp(sequence, "\x1b[?", 3) == 0 && sequence[strspn(sequence + 3, "0123456789;") + 3] == 'c') {
        settle_theme(&asked);
        *theme = asked;
        return true;
    }
    return false;
}

void stop_screen(void) {
    if (!started) return;
    started = false;
    if (block && stopping) { stop_painter(); return; }
    drop_strips();
    emit(@"\x1b]22;\x1b\\\x1b[?2031l\x1b[?1016l\x1b[?1006l\x1b[?1003l\x1b[?25h\x1b[?1049l");
    flush_out();
    if (!block) tcsetattr(STDIN_FILENO, TCSAFLUSH, &saved_mode);
}

void start_screen(Theme *theme) {
    if (!block) {
        tcgetattr(STDIN_FILENO, &saved_mode);
        struct termios mode = saved_mode;
        cfmakeraw(&mode);
        mode.c_cc[VMIN] = 0;
        mode.c_cc[VTIME] = 0;
        tcsetattr(STDIN_FILENO, TCSAFLUSH, &mode);
    }
    started = true;
    atexit(stop_screen);
    struct sigaction action = {.sa_handler = on_signal};
    for (int i = 0; i < 4; i++) sigaction((int[]){SIGWINCH, SIGTERM, SIGHUP, SIGINT}[i], &action, NULL);
    emit(@"\x1b[?1049h\x1b[?25l\x1b[?1003h\x1b[?1006h\x1b[?2031h\x1b[?1016$p");
    ask_theme();
    char reply[1024] = {0};
    size_t used = 0;
    for (double limit = now_ms() + 500; now_ms() < limit && used < sizeof reply - 1;) {
        if (poll(&(struct pollfd){in_fd, POLLIN, 0}, 1, 50) <= 0) continue;
        ssize_t n = read_input(reply + used, sizeof reply - 1 - used);
        if (n < 0) break;
        used += (size_t)n;
        char *last = strrchr(reply, '\x1b');
        if (last && strncmp(last, "\x1b[?", 3) == 0 && reply[used - 1] == 'c') break;
    }
    for (char *c = reply; (c = strchr(c, '\x1b')); c++) take_answer(c, theme);
    settle_theme(&asked);
    *theme = asked;
}

bool measure(View *view) {
    struct winsize size = block_size;
    if (!block && ioctl(STDOUT_FILENO, TIOCGWINSZ, &size) != 0) return false;
    if (size.ws_col == 0 || size.ws_row < 2 || size.ws_xpixel == 0 || size.ws_ypixel == 0) return false;
    int cell = size.ws_ypixel / size.ws_row;
    int across = size.ws_xpixel / size.ws_col;
    *view = (View){size.ws_col, size.ws_row, across, cell, across * size.ws_col, cell * (size.ws_row - 1)};
    return true;
}

NSString *const COPIED = @"Copied";

NSString *copy_bytes(const char *text, long length) {
    if (!text || length <= 0) return nil;
    if ((NSUInteger)length > 4 << 20) return @"The text is too long to copy";
    emit(@"\x1b]52;c;%@\x1b\\", [[NSData dataWithBytes:text length:(NSUInteger)length] base64EncodedStringWithOptions:0]);
    return COPIED;
}

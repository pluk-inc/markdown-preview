#import "page.h"
#include <fcntl.h>
#include <stdatomic.h>
#include <sys/mman.h>

static const int STRIP = 512, AHEAD = 16, NEAR = 5;

Layout shown;
View view;
double strips_ms;
long strips_drawn;

static NSMutableIndexSet *sent, *placed, *queued;
static NSMutableArray<NSArray<NSNumber *> *> *done;
static dispatch_queue_t painter;
static atomic_long first_wanted, last_wanted;
static uint32_t age;

void start_strips(void) {
    sent = [NSMutableIndexSet indexSet];
    placed = [NSMutableIndexSet indexSet];
    queued = [NSMutableIndexSet indexSet];
    done = [NSMutableArray array];
    age = (uint32_t)getpid();
    painter = dispatch_queue_create("painter", dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_USER_INTERACTIVE, 0));
}

long clamp_scroll(double value) { return (long)lround(fmax(0, fmin((double)MAX(0, shown.px - view.height), value))); }

static int height_of(long strip) { return (int)MIN((long)STRIP, shown.px - strip * STRIP); }
static uint32_t image_id(long strip, uint32_t of_age) { return ((of_age % 200 + 1) << 24) + (uint32_t)strip + 1; }
static unsigned versions[64];

static void memory_name(char name[32], uint32_t image) {
    snprintf(name, 32, "/mdrex-%d-%x-%u", getpid(), image, image < 64 ? versions[image] % 8 : 0);
}

void forget_shared(uint32_t image) {
    char name[32];
    memory_name(name, image);
    shm_unlink(name);
}

bool share_image(uint32_t image, int width, int height, void (^draw)(void *pixels)) {
    size_t size = (size_t)width * (size_t)height * 4;
    char name[32];
    if (image < 64) versions[image]++;
    memory_name(name, image);
    shm_unlink(name);
    int fd = shm_open(name, O_CREAT | O_EXCL | O_RDWR, 0600);
    if (fd < 0) return false;
    void *pixels = ftruncate(fd, (off_t)size) == 0 ? mmap(NULL, size, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0) : MAP_FAILED;
    close(fd);
    if (pixels == MAP_FAILED) { shm_unlink(name); return false; }
    draw(pixels);
    munmap(pixels, size);
    return true;
}

void send_image(uint32_t image, int width, int height) {
    char name[32];
    memory_name(name, image);
    NSString *encoded = [[NSData dataWithBytes:name length:strlen(name)] base64EncodedStringWithOptions:0];
    emit(@"\x1b_Ga=t,q=2,f=32,t=s,s=%d,v=%d,S=%zu,i=%u;%@\x1b\\", width, height, (size_t)width * (size_t)height * 4, image, encoded);
}

void place_part(uint32_t image, long placement, int z, long x, long y, long width, long height, long from_x, long from_y) {
    char text[256];
    int length = snprintf(text, sizeof text, "\x1b[%ld;%ldH\x1b_Ga=p,q=2,C=1,z=%d,i=%u,p=%ld,x=%ld,y=%ld,w=%ld,h=%ld,X=%ld,Y=%ld\x1b\\", y / view.cell_h + 1, x / view.cell_w + 1,
         z, image, placement, from_x, from_y, width, height, x % view.cell_w, y % view.cell_h);
    emit_bytes(text, length);
}

void place_image(uint32_t image, long placement, int z, long x, long y, long width, long height) {
    place_part(image, placement, z, x, y, width, height, 0, 0);
}

void free_image(uint32_t image) { emit(@"\x1b_Ga=d,d=I,q=2,i=%u\x1b\\", image); }

void remove_image(uint32_t image) { emit(@"\x1b_Ga=d,d=i,q=2,i=%u\x1b\\", image); }

static bool draw_to_memory(long strip) {
    int height = height_of(strip);
    return share_image(image_id(strip, age), view.width, height, ^(void *pixels) { draw_strip(&shown, pixels, view.width, height, strip * STRIP); });
}

static void request(long strip) {
    if (strip < 0 || strip * STRIP >= shown.px) return;
    if ([sent containsIndex:(NSUInteger)strip] || [queued containsIndex:(NSUInteger)strip]) return;
    [queued addIndex:(NSUInteger)strip];
    dispatch_async(painter, ^{
        @autoreleasepool {
            double start = now_ms();
            bool made = strip >= first_wanted && strip <= last_wanted && draw_to_memory(strip);
            post(done, @[@(strip), @(made), @(now_ms() - start)]);
        }
    });
}

long send_done(NSUInteger most) {
    for (NSArray<NSNumber *> *item in take(done, most)) {
        long strip = item[0].longValue;
        [queued removeIndex:(NSUInteger)strip];
        if (!item[1].boolValue) continue;
        strips_ms += item[2].doubleValue;
        strips_drawn++;
        uint32_t image = image_id(strip, age);
        send_image(image, view.width, height_of(strip));
        emit(@"\x1b[1;1H\x1b_Ga=p,q=2,C=1,z=-2,i=%u,p=2,x=0,y=0,w=1,h=1\x1b\\", image);
        [sent addIndex:(NSUInteger)strip];
    }
    @synchronized(done) { return (long)done.count; }
}

void wait_painter(void) { dispatch_sync(painter, ^{}); }

void stop_painter(void) {
    last_wanted = -1;
    forget_wide();
    forget_movies();
    wait_painter();
    for (NSArray<NSNumber *> *item in take(done, NSUIntegerMax)) {
        forget_shared(image_id(item[0].longValue, age));
    }
    [queued removeAllIndexes];
}

static void delete_strips(NSIndexSet *strips, uint32_t of_age, NSString *what) {
    [strips enumerateIndexesUsingBlock:^(NSUInteger strip, BOOL *stop) {
        emit(@"\x1b_Ga=d,%@,q=2,i=%u\x1b\\", what, image_id((long)strip, of_age));
    }];
}

void drop_strips(void) {
    stop_painter();
    delete_strips(sent, age++, @"d=I");
    [sent removeAllIndexes];
    [placed removeAllIndexes];
}

static void visible(long scroll, long *first, long *last) {
    *first = scroll / STRIP;
    *last = MIN(shown.px - 1, scroll + view.height - 1) / STRIP;
}

void frame(long scroll, NSString *name) {
    emit(@"\x1b[?2026h");
    long first, last;
    visible(scroll, &first, &last);
    first_wanted = first - AHEAD;
    last_wanted = last + AHEAD;
    send_done(1);
    bool missing = false;
    for (long strip = first; strip <= last; strip++) {
        request(strip);
        missing |= ![sent containsIndex:(NSUInteger)strip];
    }
    if (missing) {
        wait_painter();
        send_done(NSUIntegerMax);
    }
    NSMutableIndexSet *now = [NSMutableIndexSet indexSet];
    for (long strip = first; strip <= last; strip++) {
        if (![sent containsIndex:(NSUInteger)strip]) continue;
        long y = strip * STRIP - scroll, top = MAX(0, y), crop = MAX(0, -y);
        long height = MIN(height_of(strip) - crop, view.height - top);
        if (height <= 0) continue;
        place_part(image_id(strip, age), 1, -1, 0, top, view.width, height, 0, crop);
        [now addIndex:(NSUInteger)strip];
    }
    [placed removeIndexes:now];
    delete_strips(placed, age, @"d=i,p=1");
    placed = now;
    NSIndexSet *far = [sent indexesPassingTest:^BOOL(NSUInteger strip, BOOL *stop) {
        return (long)strip < first - AHEAD - 4 || (long)strip > last + AHEAD + 4;
    }];
    delete_strips(far, age, @"d=I");
    [sent removeIndexes:far];
    draw_wide(scroll);
    draw_movies(scroll);
    draw_marks(scroll);
    draw_finds(scroll);
    draw_button(scroll);
    draw_outline();
    long end = MAX(0, shown.px - view.height);
    NSString *right = [NSString stringWithFormat:in_block() ? @"%ld%% " : @"%ld%%  q quit ", end > 0 ? scroll * 100 / end : 100];
    NSUInteger room = (NSUInteger)MAX(1, view.cols - (int)right.length - 3);
    if (name.length > room) name = [[name substringToIndex:[name rangeOfComposedCharacterSequenceAtIndex:room - 1].location] stringByAppendingString:@"…"];
    emit(@"\x1b[%d;1H\x1b[K%@ %@\x1b[2m\x1b[%d;%dH%@\x1b[0m\x1b[?2026l", view.rows, find_open() ? @"" : @"\x1b[2m", name, view.rows, MAX(1, view.cols - (int)right.length + 1), right);
}

void frame_again(long scroll, NSString *name) {
    NSIndexSet *old = [sent copy];
    uint32_t old_age = age++;
    [sent removeAllIndexes];
    [placed removeAllIndexes];
    frame(scroll, name);
    delete_strips(old, old_age, @"d=I");
}

void prepare_next(long scroll, bool resting) {
    static long before;
    static bool up;
    if (scroll != before) up = scroll < before;
    before = scroll;
    long first, last;
    visible(scroll, &first, &last);
    for (long step = 1; step <= (resting ? AHEAD : NEAR); step++) request(up ? first - step : last + step);
    for (long step = 1; step <= (resting ? AHEAD : 2); step++) request(up ? last + step : first - step);
}

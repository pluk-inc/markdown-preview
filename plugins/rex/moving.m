#import "page.h"

static const double TICK = 1000.0 / 30, UNTOUCHED = 120000;
static const uint32_t FIRST = 252u << 24;
enum { RING = 4, NUMBERS = 1 << 20 };

@implementation Moving
@end

@interface Movie : NSObject {
    @public Moving *of;
    @public uint32_t first;
    @public int width, height, made, placed;
    @public unsigned long long state;
    @public NSData *ground;
    @public double start;
    @public bool busy, ready, ended, dropped, visible;
}
@end
@implementation Movie
@end

static NSMutableArray<Movie *> *movies;
static NSMutableArray<NSNumber *> *old_images;
static NSMutableDictionary<NSString *, NSNumber *> *starts;
static dispatch_queue_t movie_painter;
static double known_top, known_end = -1, touched_at, ticked_at;

static uint32_t image_of(const Movie *movie, int number) { return movie->first + (uint32_t)(number % RING); }

static double time_of(const Movie *movie) {
    double seconds = (now_ms() - movie->start) / 1000;
    return movie->of->plays > 0 && seconds >= movie->of->plays * movie->of->duration ? movie->of->duration : fmod(seconds, movie->of->duration);
}

static bool still(void) { return NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion; }

static bool make(Movie *movie, int number, double time) {
    __block bool drawn = false;
    bool shared = share_image(image_of(movie, number), movie->width, movie->height, ^(void *pixels) {
        size_t size = (size_t)movie->width * (size_t)movie->height * 4;
        if (!movie->ground) {
            draw_ground(&shown, pixels, movie->width, movie->height, movie->of->place);
            movie->ground = [NSData dataWithBytes:pixels length:size];
        }
        memcpy(pixels, movie->ground.bytes, size);
        drawn = draw_moment(movie->of, time, shown.look.scale, pixels, movie->width, movie->height);
    });
    if (shared && !drawn) forget_shared(image_of(movie, number));
    return shared && drawn;
}

static void request(Movie *movie) {
    @synchronized(movie) {
        if (movie->busy || movie->ready) return;
        movie->busy = true;
    }
    double time = time_of(movie);
    int number = movie->made + 1;
    dispatch_async(movie_painter, ^{
        bool made = false;
        if (movie->dropped) return;
        @autoreleasepool {
            unsigned long long state = moment_of(movie->of, time);
            bool same = number > 1 && state == movie->state;
            if (!same) made = make(movie, number, time);
            if (made) movie->state = state;
            @synchronized(movie) {
                movie->busy = false;
                movie->ready = made;
                movie->ended = same && time >= movie->of->duration;
                if (movie->dropped && made) forget_shared(image_of(movie, number));
            }
        }
        if (made) wake_up();
    });
}

static void drop(Movie *movie) {
    for (int i = MAX(1, movie->made - 1); i <= movie->made; i++) [old_images addObject:@(image_of(movie, i))];
    @synchronized(movie) {
        movie->dropped = true;
        if (movie->ready) forget_shared(image_of(movie, movie->made + 1));
    }
}

static void find_movies(double top, double end) {
    if (top >= known_top && end <= known_end) return;
    static uint32_t count;
    double high = end - top;
    known_top = top - high;
    known_end = end + high;
    NSMutableArray<Movie *> *now = [NSMutableArray array];
    for (Moving *each in still() ? @[] : moving_between(&shown, top, end, &known_top, &known_end)) {
        Movie *movie = nil;
        for (Movie *old in movies) if ([old->of->address isEqual:each->address] && NSEqualRects(old->of->place, each->place)) movie = old;
        if (!movie) {
            movie = [Movie new];
            movie->of = each;
            movie->first = FIRST + count++ % NUMBERS * RING;
            movie->width = (int)lround(each->place.size.width * shown.look.scale);
            movie->height = (int)lround(each->place.size.height * shown.look.scale);
            if (!starts[each->address]) starts[each->address] = @(now_ms());
            movie->start = starts[each->address].doubleValue;
            request(movie);
        }
        [now addObject:movie];
    }
    for (Movie *old in movies) if (![now containsObject:old]) drop(old);
    movies = now;
}

static bool seen(const Movie *movie, long scroll, long *x, long *y) {
    double scale = shown.look.scale;
    *x = lround((movie->of->place.origin.x + left_edge(&shown, view.width)) * scale);
    *y = lround((movie->of->place.origin.y + top_margin(shown.look)) * scale) - scroll;
    return *y < view.height && *y + movie->height > 0;
}

static void show(Movie *movie) {
    if (movie->made >= 2) free_image(image_of(movie, movie->made - 1));
    send_image(image_of(movie, ++movie->made), movie->width, movie->height);
    movie->ready = false;
}

void touch_movies(void) { touched_at = now_ms(); }

double movies_due(void) {
    bool play = false;
    for (Movie *movie in movies) play |= movie->visible && !movie->ended;
    return play && now_ms() - touched_at < UNTOUCHED ? ticked_at + TICK : INFINITY;
}

bool movies_ready(void) {
    static bool was_still;
    if (was_still != still()) {
        was_still = !was_still;
        known_end = -1;
        return true;
    }
    for (Movie *movie in movies) {
        @synchronized(movie) { if (movie->ready) return true; }
    }
    return false;
}

void movies_step(void) {
    ticked_at = now_ms();
    for (Movie *movie in movies) if (movie->visible && !movie->ended) request(movie);
}

void draw_movies(long scroll) {
    if (!movies) {
        movie_painter = dispatch_queue_create("movies", dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_USER_INITIATED, 0));
        movies = [NSMutableArray array];
        old_images = [NSMutableArray array];
        starts = [NSMutableDictionary dictionary];
        touch_movies();
    }
    double top = scroll / shown.look.scale - top_margin(shown.look);
    bool fresh = known_end < 0;
    find_movies(top, top + view.height / shown.look.scale);
    if (fresh && movies.count > 0) {
        dispatch_semaphore_t drawn = dispatch_semaphore_create(0);
        dispatch_async(movie_painter, ^{ dispatch_semaphore_signal(drawn); });
        dispatch_semaphore_wait(drawn, dispatch_time(DISPATCH_TIME_NOW, 50 * NSEC_PER_MSEC));
    }
    for (NSNumber *image in old_images) free_image(image.unsignedIntValue);
    [old_images removeAllObjects];
    for (Movie *movie in movies) {
        long x, y;
        bool visible = seen(movie, scroll, &x, &y);
        @synchronized(movie) { if (movie->ready) show(movie); }
        for (int i = MAX(1, movie->made - 1); i <= movie->made; i++) {
            long left = MAX(0, -x), above = MAX(0, -y), right = MIN(movie->width, view.width - x), below = MIN(movie->height, view.height - y);
            if (visible && right > left && below > above) place_part(image_of(movie, i), 1, i - movie->made, x + left, y + above, right - left, below - above, left, above);
            else if (movie->placed > 0) remove_image(image_of(movie, i));
        }
        movie->placed = visible ? movie->made : 0;
        movie->visible = visible;
    }
}

void forget_movies(void) {
    known_end = -1;
    if (!movies) return;
    for (Movie *movie in movies) drop(movie);
    dispatch_sync(movie_painter, ^{});
    [movies removeAllObjects];
}

void restart_movies(void) { [starts removeAllObjects]; }

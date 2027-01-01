#import "page.h"

static const long TILE_W = 2048, TILE_H = 512;
static const uint32_t FIRST = 201u << 24, IMAGES = 50u << 24;
static const double INSET = 12;

typedef struct { long left, top, width, height, full; double x, y; } Area;

@interface Tile : NSObject {
    @public uint32_t image;
    @public int width, height;
    @public bool made, sent;
}
@end
@implementation Tile
@end

static NSMutableDictionary<NSString *, Tile *> *tiles;
static NSMutableSet<NSString *> *placed;
static NSMutableArray<NSNumber *> *old_images;
static NSMutableArray<NSString *> *finished;
static long active = -1;
static double side_target;
static dispatch_queue_t side_painter;

static Area area_of(Wide wide) {
    Look look = shown.look;
    double scale = look.scale, left = left_edge(&shown, view.width), margin = top_margin(look);
    double inset = wide.place.table ? 0 : INSET * look.zoom, top = wide.place.y + inset;
    double height = wide.place.height - (wide.place.table ? 20 : 2 * inset);
    Area area = {.top = (long)floor((top + margin) * scale)};
    area.height = (long)ceil((top + height + margin) * scale) - area.top;
    area.y = area.top / scale - margin - wide.place.y;
    area.left = wide.place.table ? 0 : (long)ceil((wide.place.x + left) * scale);
    area.width = wide.place.table ? view.width : (long)floor((wide.place.x + wide.place.width + left) * scale) - area.left;
    area.x = area.left / scale - left - wide.place.x;
    area.full = area.width + (long)ceil(wide.place.most_x * scale);
    return area;
}

static long wide_at(double x, double y) {
    page_point(&shown, view.width, &x, &y);
    for (long i = 0; i < shown.wide_count; i++) {
        mdcore_scrolling_code place = shown.wide[i].place;
        if (place.y > y) break;
        if (y <= place.y + place.height && (place.table || (x >= place.x && x <= place.x + place.width))) return i;
    }
    return -1;
}

static void each_tile(long index, double at, long scroll, void (^use)(NSString *key, long column, long row, NSRect seen)) {
    Area area = area_of(shown.wide[index]);
    long from = lround(at), first = MAX(0, scroll - area.top), last = MIN(area.height, scroll + view.height - area.top);
    if (last <= first) return;
    for (long row = first / TILE_H; row * TILE_H < last; row++) {
        for (long column = from / TILE_W; column * TILE_W < MIN(area.full, from + area.width); column++) {
            NSRect tile = NSMakeRect(column * TILE_W, row * TILE_H, MIN(TILE_W, area.full - column * TILE_W), MIN(TILE_H, area.height - row * TILE_H));
            NSRect seen = NSIntersectionRect(tile, NSMakeRect(from, first, area.width, last - first));
            if (seen.size.width >= 1 && seen.size.height >= 1) use([NSString stringWithFormat:@"%ld %ld %ld", shown.wide[index].place.id, column, row], column, row, seen);
        }
    }
}

static double side_of(long index) { return shown.wide[index].place.scroll_x * shown.look.scale; }

static void start(void) {
    side_painter = dispatch_queue_create("sideways", dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_USER_INTERACTIVE, 0));
    tiles = [NSMutableDictionary dictionary];
    placed = [NSMutableSet set];
    old_images = [NSMutableArray array];
    finished = [NSMutableArray array];
}

static void request(long index, NSString *key, long column, long row) {
    static uint32_t count;
    if (tiles[key]) return;
    Area area = area_of(shown.wide[index]);
    Tile *tile = [Tile new];
    tile->image = FIRST + count++ % IMAGES;
    tile->width = (int)MIN(TILE_W, area.full - column * TILE_W);
    tile->height = (int)MIN(TILE_H, area.height - row * TILE_H);
    tiles[key] = tile;
    long id = shown.wide[index].place.id;
    double x = area.x + column * TILE_W / shown.look.scale, y = area.y + row * TILE_H / shown.look.scale;
    dispatch_async(side_painter, ^{
        @autoreleasepool {
            tile->made = share_image(tile->image, tile->width, tile->height, ^(void *pixels) { draw_wide_part(&shown, id, pixels, tile->width, tile->height, x, y); });
            post(finished, key);
        }
    });
}

static void take_finished(void) {
    for (NSString *key in take(finished, NSUIntegerMax)) {
        Tile *tile = tiles[key];
        if (!tile || tile->sent) continue;
        if (!tile->made) { [tiles removeObjectForKey:key]; continue; }
        send_image(tile->image, tile->width, tile->height);
        tile->sent = true;
    }
}

static void tell_core(void) {
    mdcore_scrolling_code *place = &shown.wide[active].place;
    if (!mdcore_code_scroll_to(shown.core, place->id, place->scroll_x)) return;
    forget_links();
    forget_marks();
    forget_finds();
}

void tell_sides(void) {
    if (active >= 0) tell_core();
}

static void finish_move(void) {
    if (active < 0) return;
    shown.wide[active].place.scroll_x = side_target / shown.look.scale;
    tell_core();
    active = -1;
}

bool move_sideways(double x, double y, double step) {
    long index = wide_at(x, y);
    if (index < 0) return false;
    if (!tiles) start();
    Wide *wide = &shown.wide[index];
    if (index != active) {
        finish_move();
        active = index;
        side_target = side_of(index);
        wide->tiled = true;
    }
    side_target = fmax(0, fmin(floor(wide->place.most_x * shown.look.scale), side_target + step));
    return true;
}

void take_sides(void) {
    for (long i = 0; i < shown.wide_count; i++) {
        mdcore_scrolling_code now, *place = &shown.wide[i].place;
        if (mdcore_scrolling_codes(shown.core, place->y, place->y + 1, &now, 1) != 1 || now.id != place->id || fabs(now.scroll_x - place->scroll_x) < 0.01) continue;
        if (i == active) active = -1;
        place->scroll_x = now.scroll_x;
        shown.wide[i].tiled = true;
        if (!tiles) start();
        forget_links();
        forget_marks();
    }
}

bool sideways_step(void) {
    if (active < 0) return false;
    double at = side_of(active);
    if (fabs(side_target - at) < 0.01) return false;
    bool ends = fabs(side_target - at) < 1.5;
    shown.wide[active].place.scroll_x = (ends ? side_target : at + (side_target - at) * 0.3) / shown.look.scale;
    if (ends || find_open() || mdcore_has_selection(shown.core)) tell_core();
    return !ends;
}

static void prepare(long index, double at, long scroll) {
    each_tile(index, at, scroll, ^(NSString *key, long column, long row, NSRect seen) { request(index, key, column, row); });
}

void prepare_wide(double x, double y, long scroll) {
    if (shown.wide_count == 0) return;
    if (!tiles) start();
    long index = wide_at(x, y);
    if (index >= 0) prepare(index, side_of(index), scroll);
}

void draw_wide(long scroll) {
    if (!tiles) return;
    for (NSNumber *image in old_images) free_image(image.unsignedIntValue);
    [old_images removeAllObjects];
    take_finished();
    NSMutableSet<NSString *> *now = [NSMutableSet set];
    for (long i = 0; i < shown.wide_count; i++) {
        if (!shown.wide[i].tiled) continue;
        Area area = area_of(shown.wide[i]);
        if (area.top > scroll + view.height) break;
        double at = side_of(i), ahead = area.width / 2.0;
        __block bool missing = false;
        each_tile(i, at, scroll, ^(NSString *key, long column, long row, NSRect seen) {
            request(i, key, column, row);
            missing |= !tiles[key]->sent;
        });
        if (missing) {
            dispatch_sync(side_painter, ^{});
            take_finished();
        }
        if (i == active && side_target != at) prepare(i, fmax(0, at + (side_target > at ? ahead : -ahead)), scroll);
        each_tile(i, at, scroll, ^(NSString *key, long column, long row, NSRect seen) {
            if (!tiles[key]) return;
            place_part(tiles[key]->image, 1, 0, area.left + (long)seen.origin.x - lround(at), area.top + (long)seen.origin.y - scroll,
                       (long)seen.size.width, (long)seen.size.height, (long)seen.origin.x - column * TILE_W, (long)seen.origin.y - row * TILE_H);
            [now addObject:key];
        });
    }
    for (NSString *key in placed) {
        if (![now containsObject:key]) remove_image(tiles[key]->image);
    }
    placed = now;
    if (tiles.count <= 24) return;
    for (NSString *key in tiles.allKeys) {
        if (!tiles[key]->sent || [now containsObject:key]) continue;
        free_image(tiles[key]->image);
        [tiles removeObjectForKey:key];
    }
}

void forget_wide(void) {
    tell_sides();
    active = -1;
    if (!tiles) return;
    dispatch_sync(side_painter, ^{});
    for (NSString *key in take(finished, NSUIntegerMax)) if (tiles[key]->made && !tiles[key]->sent) forget_shared(tiles[key]->image);
    for (Tile *tile in tiles.allValues) if (tile->sent) [old_images addObject:@(tile->image)];
    [tiles removeAllObjects];
    [placed removeAllObjects];
}

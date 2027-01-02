#import <AppKit/AppKit.h>
#include "mdcore.h"

typedef struct { double r, g, b; } Rgb;
typedef struct { Rgb color, text, palette[7]; unsigned entries; bool dark; } Theme;
typedef struct { Theme theme; double zoom, scale; } Look;
typedef struct { int cols, rows, cell_w, cell_h, width, height; } View;
typedef enum { HIT_NONE, HIT_LINK, HIT_PICTURE, HIT_FIGURE, HIT_COPY, HIT_NOTE, HIT_NOTE_TEXT, HIT_FOLD, HIT_TASK, HIT_HEADING } HitKind;
typedef struct { HitKind kind; NSString *text; long block; } Hit;
typedef enum { LINK_NONE, LINK_WEB, LINK_FILE, LINK_PLACE } LinkKind;
typedef struct { mdcore_scrolling_code place; bool tiled; } Wide;
typedef struct {
    void *core;
    Wide *wide;
    long wide_count;
    Look look;
    double column, ms;
    long pages, px, text, number, revision;
    size_t shows;
} Layout;

double now_ms(void);
void wake_up(void);
void post(NSMutableArray *queue, id item);
NSArray *take(NSMutableArray *queue, NSUInteger most);

extern int wake[2];
extern volatile sig_atomic_t resized, stopping;
bool open_tty(void);
bool open_block(char **words);
bool in_block(void);
int input_fd(void);
ssize_t read_input(void *bytes, size_t room);
bool write_all(int fd, const void *bytes, size_t length);
void emit_bytes(const char *bytes, int length);
void emit(NSString *format, ...) NS_FORMAT_FUNCTION(1, 2);
extern NSString *const COPIED;
NSString *copy_bytes(const char *text, long length);
size_t flush_out(void);
void start_screen(Theme *theme);
void settle_theme(Theme *theme);
bool take_answer(const char *sequence, Theme *theme);
void stop_screen(void);
bool measure(View *view);
bool mouse_in_pixels(void);

double column_width(Look look, int width);
double top_margin(Look look);
double left_edge(const Layout *page, int width);
void page_point(const Layout *page, int width, double *x, double *y);
bool same_look(Look a, Look b);
mdcore_color accent(Look look);
mdcore_color shade(Look look, double amount);
NSColor *system_color(mdcore_color color);
bool lay_out_page(Layout *page, bool (^stale)(void));
void draw_strip(const Layout *page, void *pixels, int width, int height, long y);
void draw_match(const Layout *page, void *pixels, int width, int height, double x, double y, double room);
void draw_wide_part(const Layout *page, long id, void *pixels, int width, int height, double x, double y);
void use_folder(NSString *folder);
void forget_files(void);
void forget_drawn(void);
void forget_links(void);
NSData *limit_masks(NSData *data);
NSString *file_of(NSString *address, NSString *folder);
NSArray<NSString *> *take_arrived(double patience);
bool downloading(void);
bool task_at_line(NSData *source, long line, size_t *place);
Hit hit_at(const Layout *page, int width, double x, double y);
bool same_layout(const Layout *page);
void settle_again(Layout *page);
bool take_folds(void *from, void *to);
bool give_arrived(Layout *page, NSArray<NSString *> *addresses);

extern Layout shown;
extern View view;
extern double strips_ms;
extern long strips_drawn;
void start_strips(void);
bool share_image(uint32_t image, int width, int height, void (^draw)(void *pixels));
void send_image(uint32_t image, int width, int height);
void place_image(uint32_t image, long placement, int z, long x, long y, long width, long height);
void place_part(uint32_t image, long placement, int z, long x, long y, long width, long height, long from_x, long from_y);
void forget_shared(uint32_t image);
void remove_image(uint32_t image);
void free_image(uint32_t image);
void stop_painter(void);
void wait_painter(void);
void drop_strips(void);
long send_done(NSUInteger most);
void frame(long scroll, NSString *name);
void frame_again(long scroll, NSString *name);
void prepare_next(long scroll, bool resting);
long clamp_scroll(double value);

bool place_named(void *core, NSString *fragment, double *y);
LinkKind link_kind(NSString *target, NSString *folder, NSString **file, NSString **fragment);
void open_web(NSString *address, void (^done)(bool opened));

@interface Moving : NSObject {
    @public NSString *address;
    @public NSRect place;
    @public double radius, duration;
    @public long plays;
    @public id picture;
}
@end
NSArray<Moving *> *moving_between(const Layout *page, double top, double bottom, double *known_top, double *known_bottom);
unsigned long long moment_of(const Moving *moving, double time);
bool draw_moment(const Moving *moving, double time, double scale, void *pixels, int width, int height);
void draw_ground(const Layout *page, void *pixels, int width, int height, NSRect place);

void touch_movies(void);
double movies_due(void);
bool movies_ready(void);
void movies_step(void);
void draw_movies(long scroll);
void forget_movies(void);
void restart_movies(void);

bool move_sideways(double x, double y, double step);
bool sideways_step(void);
void tell_sides(void);
void draw_wide(long scroll);
void prepare_wide(double x, double y, long scroll);
void forget_wide(void);
void take_sides(void);

enum { IMAGE_MARKS = 16, IMAGE_FINDS, IMAGE_ACTIVE, IMAGE_BUTTON = IMAGE_ACTIVE + 8, IMAGE_OUTLINE };
bool send_drawn(uint32_t image, NSString *__strong *sent, NSString *what, int width, int height, double scale, void (^draw)(void));
void draw_boxes(uint32_t image, mdcore_color color, const mdcore_rect *boxes, long count, long scroll);

bool outline_open(void);
bool open_outline(double top);
void close_outline(void);
long outline_count(void);
long outline_move(long step);
void outline_scroll(long step);
bool over_outline(double x, double y, long *row);
void draw_outline(void);
void forget_outline(void);

bool find_open(void);
void open_find(void);
void close_find(void);
NSString *find_title(NSUInteger room);
bool find_erase(bool everything);
bool find_type(NSString *words);
bool find_step(bool backwards, double *top);
bool find_now(double scroll, double *top);
bool find_again(double scroll, double *top);
void draw_finds(long scroll);
void forget_finds(void);

void forget_marks(void);
void draw_marks(long scroll);
void forget_layer(void);
NSString *copy_selection(void);

int look_at_button(bool inside, double x, double y, double scroll);
bool on_button(Hit *hit);
NSString *copy_code(void);
void draw_button(long scroll);
void forget_button(void);
double copy_ends(void);
void forget_copy(void);
void prepare_button(void);

NSArray<NSString *> *pictures_near(const Layout *page, double y, NSString *wanted);
NSString *picture_file(NSString *address);
NSString *figure_file(const Layout *page, long block);
bool open_preview(NSArray<NSString *> *files, NSUInteger first);
int run_preview(int count, char **words);

void close_block(void);
int run_plugin(void);

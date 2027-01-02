#import <AppKit/AppKit.h>
#include "mdcore.h"

typedef struct { double r, g, b; } Rgb;
typedef struct { Rgb color; bool dark; double zoom, scale; } Look;
typedef struct { int cols, rows, cell_h, width, height; } View;
typedef struct {
    void *core;
    Look look;
    double column, ms;
    long pages, px, text, number;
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
void emit(NSString *format, ...) NS_FORMAT_FUNCTION(1, 2);
size_t flush_out(void);
void start_screen(Look *look);
void stop_screen(void);
bool measure(View *view);

double column_width(Look look, int width);
double top_margin(Look look);
bool same_look(Look a, Look b);
bool lay_out_page(Layout *page, bool (^stale)(void));
void draw_strip(const Layout *page, void *pixels, int width, int height, long y);
void use_folder(NSString *folder);
void forget_files(void);
void forget_drawn(void);
NSArray<NSString *> *take_arrived(double patience);
bool downloading(void);
bool give_arrived(Layout *page, NSArray<NSString *> *addresses);

extern Layout shown;
extern View view;
extern double strips_ms;
extern long strips_drawn;
void start_strips(void);
void stop_painter(void);
void wait_painter(void);
void drop_strips(void);
long send_done(NSUInteger most);
void frame(long scroll, NSString *name);
void frame_again(long scroll, NSString *name);
void prepare_next(long scroll, bool resting);
long clamp_scroll(double value);

int run_plugin(void);

#import "L1ghtLiveTweaks.h"
#import "L1ghtRemoteCall.h"
#import "LogTextView.h"
#import "TaskRop/RemoteCall.h"
#import "tweaks/remote_objc.h"
#import "tweaks/sb_walk.h"
#import "tweaks/statbar.h"
#import "tweaks/nsbar.h"

#import <Foundation/Foundation.h>
#import <dispatch/dispatch.h>
#import <math.h>
#import <stdatomic.h>
#import <stdio.h>
#import <string.h>
#import <stdlib.h>
#import <unistd.h>

#pragma mark - Shared helpers

static uint64_t live_safe_msg(uint64_t obj, const char *selName,
                              uint64_t a0, uint64_t a1, uint64_t a2, uint64_t a3) {
    if (!r_is_objc_ptr(obj) || !selName) return 0;
    if (!r_responds_main(obj, selName)) return 0;
    return r_msg2_main(obj, selName, a0, a1, a2, a3);
}

static uint64_t live_icon_controller(void) {
    uint64_t cls = r_class("SBIconController");
    if (!r_is_objc_ptr(cls)) return 0;
    return r_msg2(cls, "sharedInstance", 0, 0, 0, 0);
}

static uint64_t live_icon_manager(uint64_t ctrl) {
    return live_safe_msg(ctrl, "iconManager", 0, 0, 0, 0);
}

static uint64_t live_root_folder_controller(uint64_t ctrl, uint64_t mgr) {
    uint64_t roots[] = { mgr, ctrl };
    const char *sels[] = { "rootFolderController", "_rootFolderController",
                           "rootFolderViewController", NULL };
    for (int i = 0; i < 2; i++) {
        if (!r_is_objc_ptr(roots[i])) continue;
        for (int s = 0; sels[s]; s++) {
            uint64_t fc = live_safe_msg(roots[i], sels[s], 0, 0, 0, 0);
            if (r_is_objc_ptr(fc)) return fc;
        }
    }
    return 0;
}

static uint64_t live_dock_list_view(uint64_t ctrl, uint64_t mgr, uint64_t rootFC) {
    uint64_t dock = live_safe_msg(mgr, "dockListView", 0, 0, 0, 0);
    if (!r_is_objc_ptr(dock)) dock = live_safe_msg(ctrl, "dockListView", 0, 0, 0, 0);
    if (!r_is_objc_ptr(dock)) dock = live_safe_msg(rootFC, "dockListView", 0, 0, 0, 0);
    return dock;
}

#pragma mark - StatBar / NSBar live loops

static _Atomic bool gStatActive;
static _Atomic bool gNSBarActive;
static dispatch_source_t gStatTimer;
static dispatch_source_t gNSBarTimer;
static _Atomic int gStatCelsius;
static _Atomic int gStatNet;
static _Atomic int gStatCPU;
static _Atomic int gStatLabels;
static _Atomic int gStatNetOnly;
static _Atomic int gNSBarPosition;

static dispatch_source_t live_make_timer(uint64_t intervalNs, dispatch_block_t handler) {
    dispatch_source_t timer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0,
                                                     dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0));
    dispatch_source_set_timer(timer, dispatch_time(DISPATCH_TIME_NOW, 0), intervalNs, intervalNs / 4);
    dispatch_source_set_event_handler(timer, handler);
    dispatch_resume(timer);
    return timer;
}

BOOL L1ghtLiveStatBarStart(BOOL celsius, BOOL showNet, BOOL showCPU,
                           BOOL showLabels, BOOL networkOnly) {
    L1ghtLiveStatBarStop();
    atomic_store(&gStatCelsius, celsius ? 1 : 0);
    atomic_store(&gStatNet, showNet ? 1 : 0);
    atomic_store(&gStatCPU, showCPU ? 1 : 0);
    atomic_store(&gStatLabels, showLabels ? 1 : 0);
    atomic_store(&gStatNetOnly, networkOnly ? 1 : 0);
    BOOL ok = L1ghtRemoteCallApplyStatBar(celsius, showNet, showCPU, showLabels, networkOnly);
    if (!ok) return NO;
    atomic_store(&gStatActive, true);
    gStatTimer = live_make_timer(NSEC_PER_SEC, ^{
        if (!atomic_load(&gStatActive)) return;
        (void)L1ghtRemoteCallApplyStatBar(atomic_load(&gStatCelsius) != 0,
                                          atomic_load(&gStatNet) != 0,
                                          atomic_load(&gStatCPU) != 0,
                                          atomic_load(&gStatLabels) != 0,
                                          atomic_load(&gStatNetOnly) != 0);
    });
    return YES;
}

void L1ghtLiveStatBarStop(void) {
    atomic_store(&gStatActive, false);
    if (gStatTimer) {
        dispatch_source_cancel(gStatTimer);
        gStatTimer = nil;
    }
    if (L1ghtRemoteCallIsReady()) {
        (void)L1ghtRemoteCallStopStatBar();
    }
}

BOOL L1ghtLiveStatBarActive(void) { return atomic_load(&gStatActive); }

BOOL L1ghtLiveNSBarStart(NSInteger position) {
    L1ghtLiveNSBarStop();
    atomic_store(&gNSBarPosition, (int)position);
    BOOL ok = L1ghtRemoteCallApplyNSBar(position);
    if (!ok) return NO;
    atomic_store(&gNSBarActive, true);
    gNSBarTimer = live_make_timer(NSEC_PER_SEC, ^{
        if (!atomic_load(&gNSBarActive)) return;
        (void)L1ghtRemoteCallApplyNSBar(atomic_load(&gNSBarPosition));
    });
    return YES;
}

void L1ghtLiveNSBarStop(void) {
    atomic_store(&gNSBarActive, false);
    if (gNSBarTimer) {
        dispatch_source_cancel(gNSBarTimer);
        gNSBarTimer = nil;
    }
    if (L1ghtRemoteCallIsReady()) {
        (void)L1ghtRemoteCallStopNSBar();
    }
}

BOOL L1ghtLiveNSBarActive(void) { return atomic_load(&gNSBarActive); }

#pragma mark - Cylinder Reborn (live page transition engine)

typedef struct { double x, y, w, h; } LiveRect;   // CGRect
typedef struct { double x, y; } LivePoint;         // CGPoint
typedef struct { double m[16]; } LiveTransform3D;  // CATransform3D on 64-bit

static _Atomic bool gCylActive;
static _Atomic int gCylStyle;
static dispatch_source_t gCylTimer;
static _Atomic bool gDock3DActive;
static _Atomic double gDock3DIntensity;
static dispatch_source_t gDock3DTimer;

static uint64_t gCylScrollView;
static uint64_t gCylPages[32];
static uint64_t gCylLayers[32];
static int gCylPageCount;
static double gCylPageWidth;
static int gCylPid;
static int gCylTicks;
static double gCylLastOffsetX;
static bool gCylHaveOffset;

static uint64_t gDock3DLayer;
static int gDock3DPid;
static int gDock3DTicks;

static void cyl_identity(LiveTransform3D *t) {
    memset(t, 0, sizeof(*t));
    t->m[0] = t->m[5] = t->m[10] = t->m[15] = 1.0;
}

static void cyl_apply_transform(uint64_t layer, const LiveTransform3D *t, double opacity) {
    if (!r_is_objc_ptr(layer)) return;
    r_msg2_main_raw(layer, "setTransform:", t, sizeof(*t),
                    NULL, 0, NULL, 0, NULL, 0);
    float op = (float)opacity;
    r_msg2_main_raw(layer, "setOpacity:", &op, sizeof(op),
                    NULL, 0, NULL, 0, NULL, 0);
}

static void cyl_restore_layers_in_session(void) {
    LiveTransform3D ident;
    cyl_identity(&ident);
    for (int i = 0; i < gCylPageCount && i < 32; i++) {
        cyl_apply_transform(gCylLayers[i], &ident, 1.0);
    }
}

static void cyl_clear_cache(void) {
    gCylScrollView = 0;
    gCylPageCount = 0;
    gCylPageWidth = 0;
    gCylPid = 0;
    gCylTicks = 0;
    gCylLastOffsetX = 0;
    gCylHaveOffset = false;
    memset(gCylPages, 0, sizeof(gCylPages));
    memset(gCylLayers, 0, sizeof(gCylLayers));
}

static bool cyl_resolve_in_session(void) {
    cyl_clear_cache();
    uint64_t ctrl = live_icon_controller();
    if (!r_is_objc_ptr(ctrl)) return false;
    uint64_t mgr = live_icon_manager(ctrl);
    uint64_t rootFC = live_root_folder_controller(ctrl, mgr);
    if (!r_is_objc_ptr(rootFC)) return false;
    uint64_t rootView = live_safe_msg(rootFC, "rootFolderView", 0, 0, 0, 0);
    if (!r_is_objc_ptr(rootView)) rootView = live_safe_msg(rootFC, "folderView", 0, 0, 0, 0);
    if (!r_is_objc_ptr(rootView)) rootView = live_safe_msg(rootFC, "view", 0, 0, 0, 0);
    if (!r_is_objc_ptr(rootView)) return false;

    uint64_t clsListView = r_class("SBIconListView");
    uint64_t dockLV = live_dock_list_view(ctrl, mgr, rootFC);
    uint64_t rawPages[40] = {0};
    int rawCount = 0;
    uint64_t lists = r_msg2_main_retained(rootView, "iconListViews");
    if (r_is_objc_ptr(lists)) {
        rawCount = r_array_items_of_class(lists, clsListView, rawPages, 40);
        r_release(lists);
    }
    if (rawCount <= 0) {
        rawCount = sb_collect_views_main(rootView, clsListView, rawPages, 40);
    }
    if (rawCount <= 0) {
        rawCount = sb_collect_views_in_windows_main(clsListView, rawPages, 40);
    }
    int n = 0;
    for (int i = 0; i < rawCount && n < 32; i++) {
        uint64_t page = rawPages[i];
        if (!r_is_objc_ptr(page)) continue;
        if (r_is_objc_ptr(dockLV) && page == dockLV) continue;
        uint64_t layer = r_msg2_main(page, "layer", 0, 0, 0, 0);
        if (!r_is_objc_ptr(layer)) continue;
        gCylPages[n] = page;
        gCylLayers[n] = layer;
        n++;
    }
    if (n <= 0) return false;

    uint64_t scroll = 0;
    const char *scrollSels[] = { "scrollView", "_scrollView", "iconScrollView", "contentScrollView", NULL };
    for (int s = 0; scrollSels[s] && !r_is_objc_ptr(scroll); s++) {
        scroll = live_safe_msg(rootView, scrollSels[s], 0, 0, 0, 0);
    }
    if (!r_is_objc_ptr(scroll)) {
        uint64_t clsScroll = r_class("UIScrollView");
        uint64_t scrolls[8] = {0};
        int sc = sb_collect_views_main(rootView, clsScroll, scrolls, 8);
        if (sc <= 0) sc = sb_collect_views_in_windows_main(clsScroll, scrolls, 8);
        for (int i = 0; i < sc; i++) {
            LiveRect b = {0};
            if (!r_is_objc_ptr(scrolls[i])) continue;
            if (!r_msg2_main_struct_ret(scrolls[i], "bounds", &b, sizeof(b),
                                        NULL, 0, NULL, 0, NULL, 0, NULL, 0)) continue;
            if (b.w >= 120.0 && b.h >= 120.0) {
                scroll = scrolls[i];
                break;
            }
        }
    }
    if (!r_is_objc_ptr(scroll)) return false;

    LiveRect pb = {0};
    double width = 0;
    if (r_msg2_main_struct_ret(gCylPages[0], "bounds", &pb, sizeof(pb),
                               NULL, 0, NULL, 0, NULL, 0, NULL, 0)) {
        width = pb.w;
    }
    if (!(width > 0)) {
        LiveRect sb = {0};
        if (r_msg2_main_struct_ret(scroll, "bounds", &sb, sizeof(sb),
                                   NULL, 0, NULL, 0, NULL, 0, NULL, 0)) {
            width = sb.w;
        }
    }
    if (!(width > 0)) return false;

    gCylScrollView = scroll;
    gCylPageCount = n;
    gCylPageWidth = width;
    gCylPid = remote_call_current_pid();
    printf("[CYLINDER] pages=%d width=%.1f scroll=0x%llx\n", n, width,
           (unsigned long long)scroll);
    return true;
}

static bool cyl_tick_in_session(void) {
    if (!atomic_load(&gCylActive)) return true;
    int style = atomic_load(&gCylStyle);
    int pid = remote_call_current_pid();
    if (pid != gCylPid || gCylPageCount <= 0 || !r_is_objc_ptr(gCylScrollView)) {
        if (!cyl_resolve_in_session()) return true;
    }
    gCylTicks++;
    if (gCylTicks > 1 && (gCylTicks % 240) == 0) {
        // Periodically drop cached views so SpringBoard layout changes
        // (rotation, respring, icon move) are picked up. Restore first.
        cyl_restore_layers_in_session();
        if (!cyl_resolve_in_session()) return true;
    }

    LivePoint offset = {0, 0};
    if (!r_msg2_main_struct_ret(gCylScrollView, "contentOffset", &offset, sizeof(offset),
                                NULL, 0, NULL, 0, NULL, 0, NULL, 0)) {
        cyl_clear_cache();
        return false;
    }
    if (gCylHaveOffset && fabs(offset.x - gCylLastOffsetX) < 0.01) return true;
    gCylHaveOffset = true;
    gCylLastOffsetX = offset.x;

    const double width = gCylPageWidth;
    for (int i = 0; i < gCylPageCount && i < 32; i++) {
        double p = (offset.x - (double)i * width) / width;
        if (p > 1.5) p = 1.5;
        if (p < -1.5) p = -1.5;
        double ap = fabs(p);
        LiveTransform3D t;
        cyl_identity(&t);
        double opacity = 1.0;

        if (style == 0) { // Cube
            if (ap > 1.02) {
                opacity = 0.0;
            } else {
                double angle = p * (M_PI_2);
                double c = cos(angle), s = sin(angle);
                t.m[0] = c;
                t.m[2] = -s;
                t.m[8] = s;
                t.m[10] = c;
                t.m[11] = -1.0 / 900.0;
                t.m[12] = p * width * 0.5;
            }
        } else if (style == 1) { // Page Turn
            if (ap > 1.08) {
                opacity = 0.0;
            } else {
                double angle = p * 1.30;
                double c = cos(angle), s = sin(angle);
                t.m[0] = c;
                t.m[2] = -s;
                t.m[8] = s;
                t.m[10] = c;
                t.m[11] = -1.0 / 1100.0;
                t.m[12] = p * width * 0.28;
                opacity = 1.0 - 0.30 * ap;
            }
        } else if (style == 2) { // Fade
            if (ap > 1.05) {
                opacity = 0.0;
            } else {
                double scale = 1.0 - 0.06 * ap;
                t.m[0] = scale;
                t.m[5] = scale;
                t.m[12] = p * width * 0.05;
                opacity = 1.0 - 0.85 * ap;
            }
        } else if (style == 3) { // Zoom
            if (ap > 1.05) {
                opacity = 0.0;
            } else {
                double scale = 1.0 - 0.18 * ap;
                t.m[0] = scale;
                t.m[5] = scale;
                t.m[12] = p * width * 0.18;
                opacity = 1.0 - 0.55 * ap;
            }
        } else { // Wave
            if (ap > 1.08) {
                opacity = 0.0;
            } else {
                double a = p * 0.22;
                double c = cos(a), s = sin(a);
                double scaleY = 1.0 - 0.08 * ap;
                t.m[0] = c;
                t.m[1] = s;
                t.m[4] = -s;
                t.m[5] = c * scaleY;
                t.m[11] = -1.0 / 1000.0;
                t.m[12] = p * width * 0.10;
                opacity = 1.0 - 0.25 * ap;
            }
        }
        if (opacity < 0.0) opacity = 0.0;
        cyl_apply_transform(gCylLayers[i], &t, opacity);
    }
    return true;
}

BOOL L1ghtCylinderRebornStart(NSInteger style) {
    if (style < 0 || style > 4) return NO;
    L1ghtCylinderRebornStop();
    atomic_store(&gCylStyle, (int)style);
    atomic_store(&gCylActive, true);
    BOOL ok = L1ghtRemoteCallRunInSession(^BOOL{
        return cyl_tick_in_session() && gCylPageCount > 0;
    });
    if (!ok) {
        atomic_store(&gCylActive, false);
        return NO;
    }
    gCylTimer = live_make_timer(NSEC_PER_SEC / 20, ^{
        if (!atomic_load(&gCylActive)) return;
        (void)L1ghtRemoteCallRunInSession(^BOOL{
            return cyl_tick_in_session();
        });
    });
    return YES;
}

void L1ghtCylinderRebornStop(void) {
    atomic_store(&gCylActive, false);
    if (gCylTimer) {
        dispatch_source_cancel(gCylTimer);
        gCylTimer = nil;
    }
    if (L1ghtRemoteCallIsReady() && gCylPageCount > 0) {
        (void)L1ghtRemoteCallRunInSession(^BOOL{
            cyl_restore_layers_in_session();
            return YES;
        });
    }
    cyl_clear_cache();
}

BOOL L1ghtCylinderRebornActive(void) { return atomic_load(&gCylActive); }

#pragma mark - Dock 3D (perspective Dock)

static bool dock3d_resolve_in_session(void) {
    gDock3DLayer = 0;
    gDock3DPid = remote_call_current_pid();
    uint64_t ctrl = live_icon_controller();
    if (!r_is_objc_ptr(ctrl)) return false;
    uint64_t mgr = live_icon_manager(ctrl);
    uint64_t rootFC = live_root_folder_controller(ctrl, mgr);
    uint64_t dock = live_dock_list_view(ctrl, mgr, rootFC);
    if (!r_is_objc_ptr(dock)) return false;
    uint64_t layer = r_msg2_main(dock, "layer", 0, 0, 0, 0);
    if (!r_is_objc_ptr(layer)) return false;
    gDock3DLayer = layer;
    return true;
}

static bool dock3d_tick_in_session(void) {
    if (!atomic_load(&gDock3DActive)) return true;
    int pid = remote_call_current_pid();
    if (pid != gDock3DPid || !r_is_objc_ptr(gDock3DLayer)) {
        if (!dock3d_resolve_in_session()) return true;
    }
    gDock3DTicks++;
    if (gDock3DTicks > 1 && (gDock3DTicks % 6) == 0) {
        // Re-resolve periodically; SpringBoard rebuilds the dock view on
        // layout changes and drops our transform with the old layer.
        gDock3DLayer = 0;
        if (!dock3d_resolve_in_session()) return true;
    }
    if (!r_is_objc_ptr(gDock3DLayer)) return true;
    double intensity = atomic_load(&gDock3DIntensity);
    if (intensity < 0.2) intensity = 0.2;
    if (intensity > 1.0) intensity = 1.0;
    double angle = 0.32 * intensity; // ~18 degrees at 1.0
    double c = cos(angle);
    double s = sin(angle);
    double scale = 1.0 - 0.06 * intensity;
    LiveTransform3D t;
    cyl_identity(&t);
    t.m[0] = scale;
    t.m[5] = c * scale;
    t.m[6] = -s * scale;
    t.m[9] = s * scale;
    t.m[10] = c * scale;
    t.m[11] = -1.0 / 800.0;
    t.m[13] = -6.0 * intensity;
    r_msg2_main_raw(gDock3DLayer, "setTransform:", &t, sizeof(t),
                    NULL, 0, NULL, 0, NULL, 0);
    return true;
}

BOOL L1ghtDock3DStart(double intensity) {
    if (intensity < 0.2) intensity = 0.2;
    if (intensity > 1.0) intensity = 1.0;
    L1ghtDock3DStop();
    atomic_store(&gDock3DIntensity, intensity);
    atomic_store(&gDock3DActive, true);
    BOOL ok = L1ghtRemoteCallRunInSession(^BOOL{
        return dock3d_tick_in_session() && r_is_objc_ptr(gDock3DLayer);
    });
    if (!ok) {
        atomic_store(&gDock3DActive, false);
        return NO;
    }
    gDock3DTimer = live_make_timer(NSEC_PER_SEC / 2, ^{
        if (!atomic_load(&gDock3DActive)) return;
        (void)L1ghtRemoteCallRunInSession(^BOOL{
            return dock3d_tick_in_session();
        });
    });
    return YES;
}

void L1ghtDock3DStop(void) {
    atomic_store(&gDock3DActive, false);
    if (gDock3DTimer) {
        dispatch_source_cancel(gDock3DTimer);
        gDock3DTimer = nil;
    }
    if (L1ghtRemoteCallIsReady() && r_is_objc_ptr(gDock3DLayer)) {
        LiveTransform3D ident;
        cyl_identity(&ident);
        float op = 1.0f;
        (void)L1ghtRemoteCallRunInSession(^BOOL{
            if (r_is_objc_ptr(gDock3DLayer)) {
                r_msg2_main_raw(gDock3DLayer, "setTransform:", &ident, sizeof(ident),
                                NULL, 0, NULL, 0, NULL, 0);
                r_msg2_main_raw(gDock3DLayer, "setOpacity:", &op, sizeof(op),
                                NULL, 0, NULL, 0, NULL, 0);
            }
            return YES;
        });
    }
    gDock3DLayer = 0;
    gDock3DPid = 0;
    gDock3DTicks = 0;
}

BOOL L1ghtDock3DActive(void) { return atomic_load(&gDock3DActive); }


#pragma mark - MobileGoose (RemoteCall port)

typedef struct { double x, y; } LiveGoosePoint;

static _Atomic bool gGooseActive;
static dispatch_source_t gGooseTimer;
static uint64_t gGooseWindow;
static uint64_t gGooseRootView;
static uint64_t gGooseLabel;
static uint64_t gGooseBubble;
static uint64_t gGooseHonks[4];
static int gGoosePid;
static double gGooseX, gGooseY, gGooseVX, gGooseVY;
static double gGooseW = 390.0, gGooseH = 844.0;
static int gGooseTicks;
static bool gGooseHonking;

static uint64_t goose_nsstring(const char *s) {
    uint64_t buf = r_alloc_str(s ?: "");
    if (!buf) return 0;
    uint64_t cls = r_class("NSString");
    uint64_t alloc = r_is_objc_ptr(cls) ? r_msg2(cls, "alloc", 0, 0, 0, 0) : 0;
    uint64_t str = r_is_objc_ptr(alloc) ? r_msg2(alloc, "initWithUTF8String:", buf, 0, 0, 0) : 0;
    r_free(buf);
    return str;
}

static bool goose_send_double(uint64_t obj, const char *sel, double v) {
    if (!r_is_objc_ptr(obj)) return false;
    r_msg2_main_raw(obj, sel, &v, sizeof(v), NULL, 0, NULL, 0, NULL, 0);
    return true;
}

static bool goose_set_center(uint64_t obj, double x, double y) {
    if (!r_is_objc_ptr(obj)) return false;
    LiveGoosePoint p = { x, y };
    r_msg2_main_raw(obj, "setCenter:", &p, sizeof(p), NULL, 0, NULL, 0, NULL, 0);
    return true;
}

static bool goose_resolve_in_session(void) {
    gGooseWindow = 0; gGooseRootView = 0; gGooseLabel = 0; gGooseBubble = 0;
    gGoosePid = remote_call_current_pid();
    if (gGoosePid <= 0) return false;

    uint64_t app = r_msg2_main(r_class("UIApplication"), "sharedApplication", 0, 0, 0, 0);
    if (!r_is_objc_ptr(app)) return false;

    uint64_t keyWin = r_msg2_main(app, "keyWindow", 0, 0, 0, 0);
    uint64_t scene = 0;
    LiveRect bounds = {0, 0, gGooseW, gGooseH};
    if (r_is_objc_ptr(keyWin)) {
        scene = r_msg2_main(keyWin, "windowScene", 0, 0, 0, 0);
        LiveRect b = {0};
        if (r_msg2_main_struct_ret(keyWin, "bounds", &b, sizeof(b),
                                   NULL, 0, NULL, 0, NULL, 0, NULL, 0) && b.w > 80 && b.h > 80) {
            bounds = b;
        }
    }
    if (!r_is_objc_ptr(scene)) {
        uint64_t screen = r_msg2_main(r_class("UIScreen"), "mainScreen", 0, 0, 0, 0);
        LiveRect b = {0};
        if (r_is_objc_ptr(screen) &&
            r_msg2_main_struct_ret(screen, "bounds", &b, sizeof(b),
                                   NULL, 0, NULL, 0, NULL, 0, NULL, 0) && b.w > 80 && b.h > 80) {
            bounds = b;
        } else {
            uint64_t windows = r_msg2_main_retained(app, "windows");
            if (r_is_objc_ptr(windows)) {
                uint64_t count = r_msg2_main(windows, "count", 0, 0, 0, 0);
                if (count > 0 && count < 64) {
                    uint64_t win = r_msg2_main(windows, "objectAtIndex:", 0, 0, 0, 0);
                    if (r_is_objc_ptr(win)) {
                        scene = r_msg2_main(win, "windowScene", 0, 0, 0, 0);
                        LiveRect b2 = {0};
                        if (r_msg2_main_struct_ret(win, "bounds", &b2, sizeof(b2),
                                                   NULL, 0, NULL, 0, NULL, 0, NULL, 0) && b2.w > 80 && b2.h > 80) bounds = b2;
                    }
                }
                r_release(windows);
            }
        }
    }
    if (!r_is_objc_ptr(scene)) return false;
    gGooseW = bounds.w; gGooseH = bounds.h;

    uint64_t windowClass = r_class("UIWindow");
    uint64_t winAlloc = r_msg2(windowClass, "alloc", 0, 0, 0, 0);
    uint64_t win = r_is_objc_ptr(winAlloc) ? r_msg2_main(winAlloc, "initWithWindowScene:", scene, 0, 0, 0) : 0;
    if (!r_is_objc_ptr(win)) return false;
    r_msg2_main_raw(win, "setFrame:", &bounds, sizeof(bounds), NULL, 0, NULL, 0, NULL, 0);
    uint64_t clear = r_msg2_main(r_class("UIColor"), "clearColor", 0, 0, 0, 0);
    if (r_is_objc_ptr(clear)) r_msg2_main(win, "setBackgroundColor:", clear, 0, 0, 0);
    goose_send_double(win, "setWindowLevel:", 100000.0);
    r_msg2_main(win, "setUserInteractionEnabled:", 0, 0, 0, 0);

    uint64_t vcAlloc = r_msg2_main(r_class("UIViewController"), "alloc", 0, 0, 0, 0);
    uint64_t vc = r_is_objc_ptr(vcAlloc) ? r_msg2_main(vcAlloc, "init", 0, 0, 0, 0) : 0;
    if (!r_is_objc_ptr(vc)) return false;
    r_msg2_main(win, "setRootViewController:", vc, 0, 0, 0);
    uint64_t rootView = r_msg2_main(vc, "view", 0, 0, 0, 0);
    if (!r_is_objc_ptr(rootView)) return false;
    if (r_is_objc_ptr(clear)) r_msg2_main(rootView, "setBackgroundColor:", clear, 0, 0, 0);

    uint64_t labelClass = r_class("UILabel");
    LiveRect gooseFrame = {0, 0, 76, 76};
    uint64_t gAlloc = r_msg2_main(labelClass, "alloc", 0, 0, 0, 0);
    uint64_t goose = r_is_objc_ptr(gAlloc) ? r_msg2_main_raw(gAlloc, "initWithFrame:", &gooseFrame, sizeof(gooseFrame),
                                                             NULL, 0, NULL, 0, NULL, 0) : 0;
    if (!r_is_objc_ptr(goose)) return false;
    uint64_t emoji = goose_nsstring("\xF0\x9F\xAA\xBF");
    if (emoji) r_msg2_main(goose, "setText:", emoji, 0, 0, 0, 0);
    double gooseFontSize = 54.0;
    uint64_t font = r_msg2_main_raw(r_class("UIFont"), "systemFontOfSize:", &gooseFontSize, sizeof(gooseFontSize),
                                    NULL, 0, NULL, 0, NULL, 0);
    if (r_is_objc_ptr(font)) r_msg2_main(goose, "setFont:", font, 0, 0, 0, 0);
    if (r_is_objc_ptr(clear)) r_msg2_main(goose, "setBackgroundColor:", clear, 0, 0, 0);
    r_msg2_main(goose, "setTextAlignment:", 1, 0, 0, 0);
    r_msg2_main(goose, "setUserInteractionEnabled:", 0, 0, 0, 0);
    r_msg2_main(rootView, "addSubview:", goose, 0, 0, 0);

    LiveRect bubbleFrame = {0, 0, 130, 30};
    uint64_t bAlloc = r_msg2_main(labelClass, "alloc", 0, 0, 0, 0);
    uint64_t bubble = r_is_objc_ptr(bAlloc) ? r_msg2_main_raw(bAlloc, "initWithFrame:", &bubbleFrame, sizeof(bubbleFrame),
                                                              NULL, 0, NULL, 0, NULL, 0) : 0;
    if (r_is_objc_ptr(bubble)) {
        const char *honkTexts[4] = { "HONK!", "honk honk", "quack!", "goose!" };
        for (int i = 0; i < 4; i++) gGooseHonks[i] = goose_nsstring(honkTexts[i]);
        if (gGooseHonks[0]) r_msg2_main(bubble, "setText:", gGooseHonks[0], 0, 0, 0, 0);
        double fs = 15.0;
        uint64_t bfont = r_msg2_main_raw(r_class("UIFont"), "boldSystemFontOfSize:", &fs, sizeof(fs),
                                         NULL, 0, NULL, 0, NULL, 0);
        if (r_is_objc_ptr(bfont)) r_msg2_main(bubble, "setFont:", bfont, 0, 0, 0, 0);
        uint64_t black = r_msg2_main(r_class("UIColor"), "blackColor", 0, 0, 0, 0);
        uint64_t white = r_msg2_main(r_class("UIColor"), "whiteColor", 0, 0, 0, 0);
        if (r_is_objc_ptr(black)) r_msg2_main(bubble, "setTextColor:", black, 0, 0, 0, 0);
        if (r_is_objc_ptr(white)) r_msg2_main(bubble, "setBackgroundColor:", white, 0, 0, 0, 0);
        r_msg2_main(bubble, "setTextAlignment:", 1, 0, 0, 0);
        r_msg2_main(bubble, "setNumberOfLines:", 1, 0, 0, 0);
        r_msg2_main(bubble, "setUserInteractionEnabled:", 0, 0, 0, 0);
        r_msg2_main(bubble, "setHidden:", 1, 0, 0, 0);
        r_msg2_main(rootView, "addSubview:", bubble, 0, 0, 0);
    }

    gGooseWindow = win; gGooseRootView = rootView; gGooseLabel = goose; gGooseBubble = bubble;
    gGooseX = 40.0 + (double)(arc4random_uniform((uint32_t)fmax(1.0, gGooseW - 150.0)));
    gGooseY = 90.0 + (double)(arc4random_uniform((uint32_t)fmax(1.0, gGooseH - 240.0)));
    double angle = (double)(arc4random_uniform(360)) * M_PI / 180.0;
    gGooseVX = cos(angle) * 46.0;
    gGooseVY = sin(angle) * 46.0;
    gGooseTicks = 0; gGooseHonking = false;
    goose_set_center(goose, gGooseX, gGooseY);
    if (r_is_objc_ptr(bubble)) goose_set_center(bubble, gGooseX, gGooseY - 58.0);
    r_msg2_main(win, "setHidden:", 0, 0, 0, 0);
    if (r_responds_main(win, "orderFront:")) r_msg2_main(win, "orderFront:", 0, 0, 0, 0);
    printf("[GOOSE] MobileGoose overlay created pid=%d screen=%.0fx%.0f\n", gGoosePid, gGooseW, gGooseH);
    return true;
}

static bool goose_tick_in_session(void) {
    if (!atomic_load(&gGooseActive)) return true;
    int pid = remote_call_current_pid();
    if (pid <= 0 || pid != gGoosePid || !r_is_objc_ptr(gGooseLabel) || !r_is_objc_ptr(gGooseWindow)) {
        if (!goose_resolve_in_session()) return true;
    }
    gGooseTicks++;
    if ((gGooseTicks % 23) == 0) {
        // New random direction, like MobileGoose's turnToRandomAngle.
        double angle = (double)(arc4random_uniform(360)) * M_PI / 180.0;
        double speed = 36.0 + (double)(arc4random_uniform(30));
        gGooseVX = cos(angle) * speed;
        gGooseVY = sin(angle) * speed;
    }
    double dt = 0.25;
    gGooseX += gGooseVX * dt;
    gGooseY += gGooseVY * dt;
    double maxX = gGooseW - 78.0;
    double maxY = gGooseH - 180.0;
    if (gGooseX < 8.0) { gGooseX = 8.0; gGooseVX = fabs(gGooseVX); }
    if (gGooseX > maxX) { gGooseX = maxX; gGooseVX = -fabs(gGooseVX); }
    if (gGooseY < 70.0) { gGooseY = 70.0; gGooseVY = fabs(gGooseVY); }
    if (gGooseY > maxY) { gGooseY = maxY; gGooseVY = -fabs(gGooseVY); }
    goose_set_center(gGooseLabel, gGooseX, gGooseY);
    if (r_is_objc_ptr(gGooseBubble)) {
        goose_set_center(gGooseBubble, gGooseX, gGooseY - 58.0);
        int phase = gGooseTicks % 36;
        bool show = (phase >= 18 && phase < 26); // honk for ~2 seconds every 9s
        if (show != gGooseHonking) {
            gGooseHonking = show;
            if (show) {
                int idx = (int)(arc4random_uniform(4));
                if (gGooseHonks[idx]) r_msg2_main(gGooseBubble, "setText:", gGooseHonks[idx], 0, 0, 0, 0);
            }
            r_msg2_main(gGooseBubble, "setHidden:", show ? 0 : 1, 0, 0, 0, 0);
        }
    }
    return true;
}

BOOL L1ghtMobileGooseStart(void) {
    L1ghtMobileGooseStop();
    atomic_store(&gGooseActive, true);
    BOOL ok = L1ghtRemoteCallRunInSession(^BOOL{
        return goose_resolve_in_session();
    });
    if (!ok) {
        atomic_store(&gGooseActive, false);
        return NO;
    }
    gGooseTimer = live_make_timer(NSEC_PER_SEC / 4, ^{
        if (!atomic_load(&gGooseActive)) return;
        (void)L1ghtRemoteCallRunInSession(^BOOL{
            return goose_tick_in_session();
        });
    });
    return YES;
}

void L1ghtMobileGooseStop(void) {
    atomic_store(&gGooseActive, false);
    if (gGooseTimer) {
        dispatch_source_cancel(gGooseTimer);
        gGooseTimer = nil;
    }
    if (L1ghtRemoteCallIsReady() && r_is_objc_ptr(gGooseWindow)) {
        (void)L1ghtRemoteCallRunInSession(^BOOL{
            if (r_is_objc_ptr(gGooseWindow)) {
                r_msg2_main(gGooseWindow, "setHidden:", 1, 0, 0, 0);
            }
            return YES;
        });
    }
    gGooseWindow = 0; gGooseRootView = 0; gGooseLabel = 0; gGooseBubble = 0;
    gGoosePid = 0; gGooseTicks = 0; gGooseHonking = false;
}

BOOL L1ghtMobileGooseActive(void) { return atomic_load(&gGooseActive); }

void L1ghtLiveStopAll(void) {
    L1ghtMobileGooseStop();
    L1ghtLiveStatBarStop();
    L1ghtLiveNSBarStop();
    L1ghtCylinderRebornStop();
    L1ghtDock3DStop();
}

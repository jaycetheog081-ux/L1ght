#import "L1ghtRemoteCall.h"
#import "L1ghtTerminusBridge.h"
#import "TaskRop/RemoteCall.h"
#import "TaskRop/Exception.h"
#import "kexploit/rc_offsets.h"
#import "kexploit/kutils.h"
#import "kexploit/terminus_bridge.h"
#import "tweaks/remote_objc.h"
#import "tweaks/darksword_tweaks.h"
#import "tweaks/darksword_layout.h"
#import "tweaks/sbcustomizer.h"
#import "tweaks/respring.h"
#import "tweaks/appswitchergrid.h"
#import "tweaks/floatingdock.h"
#import "tweaks/locked_previews.h"
#import "tweaks/silent_automations.h"
#import "tweaks/switcher_autoclose.h"
#import "tweaks/powercuff.h"
#import "tweaks/gravitylite.h"
#import "tweaks/darksword_drag.h"
#import "tweaks/statbar.h"
#import "tweaks/nsbar.h"
#import "tweaks/nicebarlite.h"
#import "tweaks/sb_materials.h"
#import "L1ghtLiveTweaks.h"
#import <pthread.h>
#import <string.h>
#import <unistd.h>

static NSRecursiveLock *RCLock(void) {
    static NSRecursiveLock *lock;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        lock = [NSRecursiveLock new];
        lock.name = @"L1ghtRemoteCall.lock";
    });
    return lock;
}

static NSMutableArray<NSString *> *gTranscript;
static L1ghtRemoteCallLogHandler gHandler;
static NSString *gStatus = @"Idle";
static BOOL gBusy = NO;
static BOOL gReady = NO;

static void RCPostUpdate(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        [[NSNotificationCenter defaultCenter] postNotificationName:@"L1ghtRemoteCallDidUpdateNotification" object:nil];
    });
}

static void RCSetStatus(NSString *status) {
    @synchronized (RCLock()) { gStatus = [status copy]; }
    RCPostUpdate();
}

static void RCPersistTranscript(void) {
    NSString *docs = [NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES) firstObject];
    if (!docs.length) return;
    NSString *text = L1ghtRemoteCallTranscript();
    [text writeToFile:[docs stringByAppendingPathComponent:@"L1ghtRemoteCall.log"]
           atomically:YES encoding:NSUTF8StringEncoding error:nil];
}

void L1ghtRemoteCallAppendLogCString(const char *msg) {
    if (!msg || !msg[0]) return;
    @autoreleasepool {
        NSString *line = [NSString stringWithUTF8String:msg];
        if (!line) return;
        line = [line stringByTrimmingCharactersInSet:[NSCharacterSet newlineCharacterSet]];
        if (!line.length) return;
        L1ghtRemoteCallLogHandler handler = nil;
        @synchronized (RCLock()) {
            if (!gTranscript) gTranscript = [NSMutableArray array];
            [gTranscript addObject:line];
            if (gTranscript.count > 2500) {
                [gTranscript removeObjectsInRange:NSMakeRange(0, gTranscript.count - 2500)];
            }
            handler = gHandler;
        }
        NSLog(@"[RemoteCall] %@", line);
        if (handler) handler(line);
        RCPostUpdate();
    }
}

NSString *L1ghtRemoteCallTranscript(void) {
    @synchronized (RCLock()) {
        return [(gTranscript ?: @[]) componentsJoinedByString:@"\n"];
    }
}

void L1ghtRemoteCallClearTranscript(void) {
    @synchronized (RCLock()) { [gTranscript removeAllObjects]; }
    RCPostUpdate();
}

BOOL L1ghtRemoteCallHasProfile(void) {
    uint64_t v = 0;
    if (!terminus_bridge_remotecall_offset_present("thread_t_tro", &v) || v == 0) return NO;
    if (!terminus_bridge_remotecall_offset_present("proc_ro", &v) || v == 0) return NO;
    return YES;
}

NSString *L1ghtRemoteCallProfileDescription(void) {
    return terminus_bridge_remotecall_profile_description() ?: @"";
}

BOOL L1ghtRemoteCallIsReady(void) {
    @synchronized (RCLock()) { return gReady && remote_call_has_local_state(); }
}

BOOL L1ghtRemoteCallIsBusy(void) {
    @synchronized (RCLock()) { return gBusy; }
}

NSString *L1ghtRemoteCallStatus(void) {
    @synchronized (RCLock()) { return gStatus ?: @"Idle"; }
}

static BOOL L1ghtRCKernelReady(void) {
    NSString *name = L1ghtKernelBackendName();
    if ([name hasPrefix:@"Terminus"]) {
        if (L1ghtKernelIsActive()) return YES;
        return L1ghtKernelSessionStart(nil) == 0 && L1ghtKernelIsActive();
    }
    if (L1ghtKernelSessionStart(nil) == 0) {
        name = L1ghtKernelBackendName();
        return L1ghtKernelIsActive() && [name hasPrefix:@"Terminus"];
    }
    return NO;
}

static BOOL RCInitSpringBoardLocked(void) {
    if (!L1ghtRCKernelReady()) {
        RCSetStatus(@"Terminus KRW is not ready");
        return NO;
    }
    if (!L1ghtRemoteCallHasProfile()) {
        RCSetStatus(@"No RemoteCall profile for this device/build");
        return NO;
    }
    if (remote_call_has_local_state()) {
        if (gReady) return YES;
        abandon_remote_call();
    }
    rc_offsets_init();
    r_settle_set_mode(2);
    excport_gate_set_backgrounded(false);
    kutils_reset_self_cache();
    BOOL opened = NO;
    for (int attempt = 1; attempt <= 2 && !opened; attempt++) {
        int timeout = attempt == 1 ? 5000 : 12000;
        remote_call_set_next_init_target_threads("SpringBoard", 3);
        int rc = init_remote_call_with_first_exception_timeout("SpringBoard", false, timeout);
        if (rc == 0) {
            opened = YES;
            break;
        }
        NSString *line = [NSString stringWithFormat:@"init_remote_call(SpringBoard) attempt %d/2 failed (%d)", attempt, rc];
        L1ghtRemoteCallAppendLogCString(line.UTF8String);
        if (attempt < 2) usleep(500000);
    }
    if (!opened) {
        gReady = NO;
        RCSetStatus(@"Could not open SpringBoard RemoteCall session");
        return NO;
    }
    gReady = YES;
    RCSetStatus(@"SpringBoard RemoteCall ready");
    return YES;
}

void L1ghtRemoteCallStart(L1ghtRemoteCallLogHandler _Nullable handler) {
    @synchronized (RCLock()) {
        if (gBusy) return;
        gBusy = YES;
        gHandler = [handler copy];
    }
    RCSetStatus(@"Opening SpringBoard RemoteCall session…");
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        @autoreleasepool {
            @synchronized (RCLock()) {
                if (RCInitSpringBoardLocked()) {
                    L1ghtRemoteCallAppendLogCString("SpringBoard RemoteCall session ready");
                } else {
                    NSString *msg = [NSString stringWithFormat:@"RemoteCall failed: %@", L1ghtRemoteCallStatus()];
                    L1ghtRemoteCallAppendLogCString(msg.UTF8String);
                }
                gBusy = NO;
                gHandler = nil;
            }
            RCPersistTranscript();
            RCPostUpdate();
        }
    });
}

void L1ghtRemoteCallStop(void) {
    L1ghtLiveStopAll();
    @synchronized (RCLock()) {
        if (gBusy) return;
        gBusy = YES;
    }
    RCSetStatus(@"Closing RemoteCall session…");
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        @autoreleasepool {
            @synchronized (RCLock()) {
                if (remote_call_has_local_state()) {
                    if (remote_call_inflight_count() == 0) {
                        int rc = destroy_remote_call();
                        L1ghtRemoteCallAppendLogCString([[NSString stringWithFormat:@"destroy_remote_call rc=%d", rc] UTF8String]);
                        if (rc != 0) abandon_remote_call();
                    }
                }
                gReady = NO;
                RCSetStatus(@"RemoteCall closed");
                gBusy = NO;
            }
            RCPersistTranscript();
            RCPostUpdate();
        }
    });
}

static BOOL RCPrepareOperationLocked(void) {
    if (gReady && remote_call_has_local_state() && remote_call_current_success()) return YES;
    gReady = NO;
    return RCInitSpringBoardLocked();
}

BOOL L1ghtRemoteCallDarkSwordPending(NSInteger tweak) {
    if (tweak < 0 || tweak >= DSTweakCount) return NO;
    return darksword_tweak_undo_pending((DSTweak)tweak);
}

BOOL L1ghtRemoteCallApplyDarkSword(NSInteger tweak, BOOL enable) {
    if (tweak < 0 || tweak >= DSTweakCount) return NO;
    @synchronized (RCLock()) {
        if (!RCPrepareOperationLocked()) return NO;
        BOOL ok = NO;
        DSTweak t = (DSTweak)tweak;
        if (enable) {
            switch (t) {
                case DSTweakAppLibrary: ok = darksword_tweak_disable_app_library_in_session(); break;
                case DSTweakIconFlyIn: ok = darksword_tweak_disable_icon_fly_in_in_session(); break;
                case DSTweakNewAppDots: ok = darksword_tweak_hide_new_app_dots_in_session(); break;
                case DSTweakWakeAnimation: ok = darksword_tweak_zero_wake_animation_in_session(); break;
                case DSTweakBacklightFade: ok = darksword_tweak_zero_backlight_fade_in_session(); break;
                case DSTweakDoubleTapLock: ok = darksword_tweak_double_tap_to_lock_in_session(); break;
                default: ok = NO; break;
            }
        } else {
            if (darksword_tweak_undo_pending(t)) ok = darksword_tweak_undo_in_session(t);
            else ok = YES;
        }
        RCPersistTranscript();
        RCPostUpdate();
        return ok;
    }
}

BOOL L1ghtRemoteCallApplyLayout(double extraLeft, double extraRight,
                               double extraTop, double extraBottom,
                               double dockLeft, double dockRight,
                               double homeScale, double dockScale) {
    @synchronized (RCLock()) {
        if (!RCPrepareOperationLocked()) return NO;
        if (![NSThread isMainThread]) {
            dispatch_sync(dispatch_get_main_queue(), ^{ darksword_layout_prepare_device_info(); });
        } else {
            darksword_layout_prepare_device_info();
        }
        BOOL ok = darksword_layout_apply_in_session(extraLeft, extraRight, extraTop, extraBottom,
                                                    dockLeft, dockRight, homeScale, dockScale);
        RCPersistTranscript();
        RCPostUpdate();
        return ok;
    }
}

BOOL L1ghtRemoteCallRestoreLayout(void) {
    @synchronized (RCLock()) {
        if (!RCPrepareOperationLocked()) return NO;
        BOOL ok = darksword_layout_restore_in_session();
        RCPersistTranscript();
        RCPostUpdate();
        return ok;
    }
}

BOOL L1ghtRemoteCallApplySBCustomizer(int dockIcons, int hsCols, int hsRows,
                                     BOOL hideLabels, BOOL arrangePages,
                                     int firstPageIcons, int otherPageIcons,
                                     BOOL autoDockApp, NSString *dockBundleID) {
    @synchronized (RCLock()) {
        if (!RCPrepareOperationLocked()) return NO;
        BOOL ok = sbcustomizer_apply_in_session(dockIcons, hsCols, hsRows, hideLabels,
                                                arrangePages, firstPageIcons, otherPageIcons,
                                                autoDockApp, dockBundleID.UTF8String);
        RCPersistTranscript();
        RCPostUpdate();
        return ok;
    }
}

BOOL L1ghtRemoteCallRunInSession(BOOL (^work)(void)) {
    if (!work) return NO;
    @synchronized (RCLock()) {
        if (!RCPrepareOperationLocked()) return NO;
        BOOL ok = work();
        RCPersistTranscript();
        RCPostUpdate();
        return ok;
    }
}

BOOL L1ghtRemoteCallRespring(double delaySeconds) {
    @synchronized (RCLock()) {
        if (!RCPrepareOperationLocked()) return NO;
        ASRemovalResult result = respring_schedule_in_session(delaySeconds);
        RCPersistTranscript();
        RCPostUpdate();
        return result != ASRemovalNotScheduled;
    }
}

BOOL L1ghtRemoteCallApplyGridSwitcher(BOOL enable) {
    return L1ghtRemoteCallRunInSession(^BOOL{
        if (enable) return appswitchergrid_apply_in_session();
        if (appswitchergrid_stop_in_session()) return YES;
        appswitchergrid_forget_remote_state();
        return YES;
    });
}

BOOL L1ghtRemoteCallApplyFloatingDock(BOOL enable) {
    return L1ghtRemoteCallRunInSession(^BOOL{
        if (enable) return floatingdock_apply_in_session();
        if (floatingdock_stop_in_session()) return YES;
        floatingdock_forget_remote_state();
        return YES;
    });
}

BOOL L1ghtRemoteCallFloatingDockHasState(void) {
    return floatingdock_has_state();
}

BOOL L1ghtRemoteCallApplyLockedPreviews(BOOL enable) {
    return L1ghtRemoteCallRunInSession(^BOOL{
        if (enable) return lockedpreviews_apply_in_session();
        if (lockedpreviews_stop_in_session()) return YES;
        lockedpreviews_forget_remote_state();
        return YES;
    });
}

BOOL L1ghtRemoteCallLockedPreviewsPending(void) {
    return lockedpreviews_relock_pending();
}

NSInteger L1ghtRemoteCallSetSilentAutomations(BOOL hide) {
    __block NSInteger result = SilentAutomationsFailed;
    BOOL ran = L1ghtRemoteCallRunInSession(^BOOL{
        result = (NSInteger)silentautomations_set_in_session(hide);
        return result == SilentAutomationsDone || result == SilentAutomationsUnconfirmed;
    });
    if (!ran && result == SilentAutomationsFailed) result = SilentAutomationsFailed;
    return result;
}

NSInteger L1ghtRemoteCallSilentAutomationsStatus(void) {
    __block NSInteger result = -1;
    (void)L1ghtRemoteCallRunInSession(^BOOL{
        result = (NSInteger)silentautomations_status_in_session();
        return YES;
    });
    return result;
}

BOOL L1ghtRemoteCallApplyAutoClose(NSArray<NSString *> *bundleIDs) {
    return L1ghtRemoteCallRunInSession(^BOOL{
        return autoclose_apply_in_session(bundleIDs ?: @[]);
    });
}

BOOL L1ghtRemoteCallStopAutoClose(void) {
    return L1ghtRemoteCallRunInSession(^BOOL{
        if (autoclose_stop_in_session()) return YES;
        autoclose_forget_remote_state();
        return YES;
    });
}

BOOL L1ghtRemoteCallApplyDragCoefficient(double coefficient) {
    return L1ghtRemoteCallRunInSession(^BOOL{
        return darksword_drag_coefficient_apply(coefficient);
    });
}

BOOL L1ghtRemoteCallApplyGravity(BOOL includeDock, double magnitude,
                                  double bounce, double friction,
                                  double resistance) {
    return L1ghtRemoteCallRunInSession(^BOOL{
        GravityLiteConfig config = {0};
        config.includeDock = includeDock;
        config.magnitude = magnitude;
        config.bounce = bounce;
        config.friction = friction;
        config.resistance = resistance;
        config.angularResistance = 0.0;
        config.explosionForce = 1.0;
        return gravitylite_apply_in_session(config);
    });
}

BOOL L1ghtRemoteCallStopGravity(void) {
    return L1ghtRemoteCallRunInSession(^BOOL{
        if (gravitylite_stop_in_session()) return YES;
        gravitylite_forget_remote_state();
        return YES;
    });
}

BOOL L1ghtRemoteCallGravityShake(double force) {
    return L1ghtRemoteCallRunInSession(^BOOL{
        return gravitylite_explosion_in_session(force);
    });
}

BOOL L1ghtRemoteCallPowercuff(NSString *level) {
    @synchronized (RCLock()) {
        if (remote_call_has_local_state() && remote_call_inflight_count() == 0) {
            destroy_remote_call();
            gReady = NO;
        }
        BOOL ok = powercuff_apply(level.length ? level.UTF8String : "nominal");
        RCPersistTranscript();
        RCPostUpdate();
        return ok;
    }
}

BOOL L1ghtRemoteCallApplyStatBar(BOOL celsius, BOOL showNet,
                                 BOOL showCPU, BOOL showLabels,
                                 BOOL networkOnly) {
    return L1ghtRemoteCallRunInSession(^BOOL{
        return statbar_apply_in_session(celsius, showNet, showCPU, showLabels, networkOnly);
    });
}

BOOL L1ghtRemoteCallStopStatBar(void) {
    return L1ghtRemoteCallRunInSession(^BOOL{
        if (statbar_stop_in_session()) return YES;
        statbar_forget_remote_state();
        return YES;
    });
}

BOOL L1ghtRemoteCallApplyNSBar(NSInteger position) {
    return L1ghtRemoteCallRunInSession(^BOOL{
        NSBarPosition p = (NSBarPosition)position;
        if (p < NSBarPositionTopLeft || p > NSBarPositionCenter) p = NSBarPositionTopLeft;
        return nsbar_apply_in_session(p);
    });
}

BOOL L1ghtRemoteCallStopNSBar(void) {
    return L1ghtRemoteCallRunInSession(^BOOL{
        if (nsbar_stop_in_session()) return YES;
        nsbar_forget_remote_state();
        return YES;
    });
}

BOOL L1ghtRemoteCallApplyNiceBar(NSString *text, NSInteger slot, BOOL celsius) {
    return L1ghtRemoteCallRunInSession(^BOOL{
        NiceBarLiteConfig config;
        memset(&config, 0, sizeof(config));
        config.celsius = celsius;
        config.updateMask = 0;
        const char *cstr = text.length ? text.UTF8String : "";
        NSInteger useSlot = (slot < 0 || slot >= NiceBarLiteSlotCount) ? 0 : slot;
        if (cstr && cstr[0]) {
            config.slots[useSlot].kind = NiceBarLiteContentCustomText;
            config.slots[useSlot].customText = cstr;
        }
        return nicebarlite_apply_in_session(config);
    });
}

BOOL L1ghtRemoteCallStopNiceBar(void) {
    return L1ghtRemoteCallRunInSession(^BOOL{
        if (nicebarlite_stop_in_session()) return YES;
        nicebarlite_forget_remote_state();
        return YES;
    });
}

BOOL L1ghtRemoteCallApplyMaterials(BOOL clearDock, BOOL clearFolders, BOOL clearControlCenter) {
    return L1ghtRemoteCallRunInSession(^BOOL{
        NSMutableDictionary *config = [NSMutableDictionary dictionary];
        NSDictionary *disabled = @{ @"mode": @(SBMatModeDisabled) };
        if (clearDock) {
            config[@"dock"] = disabled;
        }
        if (clearFolders) {
            config[@"folder"] = disabled;
            config[@"folderBlur"] = disabled;
        }
        if (clearControlCenter) {
            config[@"ccBackground"] = disabled;
        }
        NSString *why = nil;
        BOOL ok = sbmat_apply_in_session(config, &why);
        if (!ok && why.length) L1ghtRemoteCallAppendLogCString(why.UTF8String);
        return ok;
    });
}

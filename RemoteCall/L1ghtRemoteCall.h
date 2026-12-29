#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

typedef void (^L1ghtRemoteCallLogHandler)(NSString *line);

FOUNDATION_EXPORT void L1ghtRemoteCallAppendLogCString(const char *msg);

FOUNDATION_EXPORT NSString *L1ghtRemoteCallTranscript(void);
FOUNDATION_EXPORT void L1ghtRemoteCallClearTranscript(void);
FOUNDATION_EXPORT BOOL L1ghtRemoteCallHasProfile(void);
FOUNDATION_EXPORT NSString *L1ghtRemoteCallProfileDescription(void);
FOUNDATION_EXPORT BOOL L1ghtRemoteCallIsReady(void);
FOUNDATION_EXPORT BOOL L1ghtRemoteCallIsBusy(void);
FOUNDATION_EXPORT NSString *L1ghtRemoteCallStatus(void);

/// Lifecycle hooks. Call from the app delegate / scene phase: closing the
/// own-process exception-port gate during background transitions avoids the
/// runningboardd task_policy_set deadlock, and background-live may be enabled
/// only after the transition settles while the silent keepalive is playing.
FOUNDATION_EXPORT void L1ghtRemoteCallAppDidBecomeActive(void);
FOUNDATION_EXPORT void L1ghtRemoteCallSetBackgrounded(BOOL backgrounded);
FOUNDATION_EXPORT void L1ghtRemoteCallSetBackgroundLive(BOOL allowed);
FOUNDATION_EXPORT void L1ghtRemoteCallSetTerminating(void);

/// Opens a SpringBoard RemoteCall session asynchronously. Terminus KRW must
/// already be initialized and the device/build needs a bundled remotecall
/// profile.
FOUNDATION_EXPORT void L1ghtRemoteCallStart(L1ghtRemoteCallLogHandler _Nullable handler);
FOUNDATION_EXPORT void L1ghtRemoteCallStop(void);

/// DarkSword SpringBoard tweaks. IDs match the DSTweak enum:
/// 0 App Library, 1 Icon Fly-In, 2 New App Dots, 3 Wake Animation,
/// 4 Backlight Fade, 5 Double Tap to Lock. Synchronous; call off-main.
FOUNDATION_EXPORT BOOL L1ghtRemoteCallDarkSwordPending(NSInteger tweak);
FOUNDATION_EXPORT BOOL L1ghtRemoteCallApplyDarkSword(NSInteger tweak, BOOL enable);

/// Home Screen / Dock layout extras (SBIconController layout configuration).
/// All deltas are added to SpringBoard's native values. Call off-main except
/// this wrapper handles preparing device info on the main thread.
FOUNDATION_EXPORT BOOL L1ghtRemoteCallApplyLayout(double extraLeft, double extraRight,
                                                 double extraTop, double extraBottom,
                                                 double dockLeft, double dockRight,
                                                 double homeScale, double dockScale);
FOUNDATION_EXPORT BOOL L1ghtRemoteCallRestoreLayout(void);

/// SBCustomizer: dock icon count (4-7), home grid columns/rows, label hiding.
/// Synchronous; call off-main.
FOUNDATION_EXPORT BOOL L1ghtRemoteCallApplySBCustomizer(int dockIcons, int hsCols, int hsRows,
                                                       BOOL hideLabels, BOOL arrangePages,
                                                       int firstPageIcons, int otherPageIcons,
                                                       BOOL autoDockApp,
                                                       NSString *_Nullable dockBundleID);

/// Runs `work` while holding the SpringBoard RemoteCall session, opening it
/// on demand. Used by every tweak wrapper and by live tweak loops.
FOUNDATION_EXPORT BOOL L1ghtRemoteCallRunInSession(BOOL (^work)(void));

/// Schedules a SpringBoard relaunch (respring) after `delaySeconds`.
FOUNDATION_EXPORT BOOL L1ghtRemoteCallRespring(double delaySeconds);

/// Cyanide / Lara tweak wrappers. All return YES when the operation completed
/// (or the undo ran) and NO when the tweak failed or the session is closed.
FOUNDATION_EXPORT BOOL L1ghtRemoteCallApplyGridSwitcher(BOOL enable);
FOUNDATION_EXPORT BOOL L1ghtRemoteCallApplyFloatingDock(BOOL enable);
FOUNDATION_EXPORT BOOL L1ghtRemoteCallFloatingDockHasState(void);
FOUNDATION_EXPORT BOOL L1ghtRemoteCallApplyLockedPreviews(BOOL enable);
FOUNDATION_EXPORT BOOL L1ghtRemoteCallLockedPreviewsPending(void);
FOUNDATION_EXPORT NSInteger L1ghtRemoteCallSetSilentAutomations(BOOL hide);
FOUNDATION_EXPORT NSInteger L1ghtRemoteCallSilentAutomationsStatus(void);
FOUNDATION_EXPORT BOOL L1ghtRemoteCallApplyAutoClose(NSArray<NSString *> *bundleIDs);
FOUNDATION_EXPORT BOOL L1ghtRemoteCallStopAutoClose(void);
FOUNDATION_EXPORT BOOL L1ghtRemoteCallApplyDragCoefficient(double coefficient);
FOUNDATION_EXPORT BOOL L1ghtRemoteCallApplyGravity(BOOL includeDock,
                                                    double magnitude,
                                                    double bounce,
                                                    double friction,
                                                    double resistance);
FOUNDATION_EXPORT BOOL L1ghtRemoteCallStopGravity(void);
FOUNDATION_EXPORT BOOL L1ghtRemoteCallGravityShake(double force);
FOUNDATION_EXPORT BOOL L1ghtRemoteCallPowercuff(NSString *level);
FOUNDATION_EXPORT BOOL L1ghtRemoteCallApplyStatBar(BOOL celsius, BOOL showNet,
                                                   BOOL showCPU, BOOL showLabels,
                                                   BOOL networkOnly);
FOUNDATION_EXPORT BOOL L1ghtRemoteCallStopStatBar(void);
FOUNDATION_EXPORT BOOL L1ghtRemoteCallApplyNSBar(NSInteger position);
FOUNDATION_EXPORT BOOL L1ghtRemoteCallStopNSBar(void);
FOUNDATION_EXPORT BOOL L1ghtRemoteCallApplyNiceBar(NSString *text, NSInteger slot, BOOL celsius);
FOUNDATION_EXPORT BOOL L1ghtRemoteCallStopNiceBar(void);
FOUNDATION_EXPORT BOOL L1ghtRemoteCallApplyMaterials(BOOL clearDock, BOOL clearFolders, BOOL clearControlCenter);

NS_ASSUME_NONNULL_END

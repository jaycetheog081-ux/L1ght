#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Live status-bar overlay tweaks (Cyanide StatBar / NSBar) refreshed from the
/// app while SpringBoard's RemoteCall session is open.
FOUNDATION_EXPORT BOOL L1ghtLiveStatBarStart(BOOL celsius, BOOL showNet,
                                              BOOL showCPU, BOOL showLabels,
                                              BOOL networkOnly);
FOUNDATION_EXPORT void L1ghtLiveStatBarStop(void);
FOUNDATION_EXPORT BOOL L1ghtLiveStatBarActive(void);
FOUNDATION_EXPORT BOOL L1ghtLiveNSBarStart(NSInteger position);
FOUNDATION_EXPORT void L1ghtLiveNSBarStop(void);
FOUNDATION_EXPORT BOOL L1ghtLiveNSBarActive(void);

/// L1ght originals not present in Lara or Cyanide.
/// Cylinder Reborn: 0 Cube, 1 Page Turn, 2 Fade, 3 Zoom, 4 Wave.
FOUNDATION_EXPORT BOOL L1ghtCylinderRebornStart(NSInteger style);
FOUNDATION_EXPORT void L1ghtCylinderRebornStop(void);
FOUNDATION_EXPORT BOOL L1ghtCylinderRebornActive(void);
/// Dock 3D: perspective-tilted Dock, intensity 0.2...1.0.
FOUNDATION_EXPORT BOOL L1ghtDock3DStart(double intensity);
FOUNDATION_EXPORT void L1ghtDock3DStop(void);
FOUNDATION_EXPORT BOOL L1ghtDock3DActive(void);

/// MobileGoose RemoteCall port: a walking goose overlay on SpringBoard with
/// periodic HONK bubbles. Runs from the app-side live timer while the
/// RemoteCall session is open.
FOUNDATION_EXPORT BOOL L1ghtMobileGooseStart(void);
FOUNDATION_EXPORT void L1ghtMobileGooseStop(void);
FOUNDATION_EXPORT BOOL L1ghtMobileGooseActive(void);

/// Cancels every live timer and restores its SpringBoard state when a session
/// is still open. Called before the RemoteCall session is torn down.
FOUNDATION_EXPORT void L1ghtLiveStopAll(void);

NS_ASSUME_NONNULL_END

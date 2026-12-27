import Combine
import Darwin
import Foundation

final class AccessController: ObservableObject {
  static let shared = AccessController()

  @Published private(set) var isWorking = false
  @Published private(set) var isReady = false
  @Published private(set) var progress = 0.0
  @Published private(set) var message = "Access has not been prepared."
  @Published private(set) var backend = "Not prepared"

  private init() {}

  private static var isDebugged: Bool {
    var info = kinfo_proc()
    var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
    var size = MemoryLayout<kinfo_proc>.stride
    return sysctl(&mib, u_int(mib.count), &info, &size, nil, 0) == 0
      && (info.kp_proc.p_flag & 0x800) != 0
  }

  func prepare() {
    guard !isWorking, !isReady else { return }
    guard DeviceGate.isSupported else {
      message = DeviceGate.unsupportedReason ?? "This device is not supported."
      L1ghtLog.shared.append("Access refused: \(message)")
      return
    }
    guard !Self.isDebugged else {
      message = "Close the debugger before preparing access."
      L1ghtLog.shared.append("Access refused: debugger attached.")
      return
    }
    isWorking = true
    progress = 0
    if DeviceGate.usesTerminus {
      backend = "Terminus (ANE)"
      L1ghtLog.shared.append("Preparing Terminus for \(DeviceGate.deviceLabel)")
      prepareTerminus()
    } else {
      backend = "DarkSword / Lara"
      L1ghtLog.shared.append("Preparing DarkSword for \(DeviceGate.deviceLabel)")
      prepareDarkSword()
    }
  }

  private func prepareTerminus() {
    message = "Preparing Terminus for this exact iOS 27 target…"
    progress = 0.05
    DispatchQueue.global(qos: .userInitiated).async {
      let status = L1ghtTerminusPrepare { line in
        DispatchQueue.main.async {
          let access = AccessController.shared
          guard access.isWorking else { return }
          L1ghtLog.shared.append("Terminus: \(line)")
          if line.contains("KASLR KERNELCACHE downloading") {
            access.message = "Downloading the exact-build kernelcache…"
            access.progress = max(access.progress, 0.1)
          } else if line.contains("KASLR DISCLOSURE") {
            access.message = "Resolving the kernel slide (this can take a minute)…"
            access.progress = max(access.progress, 0.2)
          } else if line.contains("KASLR RESOLVED") || line.contains("KASLR CACHE HIT") {
            access.message = "Kernel slide resolved; preparing the kernel primitive…"
            access.progress = max(access.progress, 0.55)
          } else if line.contains("KRW_API INIT") {
            access.message = "Kernel primitive ready; escaping the app sandbox…"
            access.progress = max(access.progress, 0.8)
          }
        }
      }
      if status == 0 {
        DispatchQueue.main.async {
          let access = AccessController.shared
          access.progress = 1
          access.isReady = true
          access.message = "Access ready. Kernel R/W and RemoteCall tweaks are available."
          access.isWorking = false
          L1ghtLog.shared.append("Access ready via Terminus; sandbox tokens cached for this boot.")
        }
      } else {
        let detail = L1ghtTerminusLastError()
        DispatchQueue.main.async {
          let access = AccessController.shared
          access.message = "Terminus failed: \(detail)"
          access.isWorking = false
          L1ghtLog.shared.append("Terminus failed: \(detail)")
        }
      }
    }
  }

  private func prepareDarkSword() {
    message = "Preparing the kernel primitive…"
    progress = 0.05
    init_offsets()
    offsets_init()
    ds_set_progress_callback { value in
      DispatchQueue.main.async {
        let access = AccessController.shared
        if access.isWorking { access.progress = max(access.progress, value) }
      }
    }
    DispatchQueue.global(qos: .userInitiated).async {
      let kernelReady = ds_run() == 0 && ds_is_ready()
      guard kernelReady else {
        DispatchQueue.main.async {
          let access = AccessController.shared
          access.message = "Access failed; no tweaks changed."
          access.isWorking = false
          L1ghtLog.shared.append("DarkSword failed to bring up kernel R/W.")
        }
        return
      }
      DispatchQueue.main.async {
        let access = AccessController.shared
        access.message = "Kernel R/W ready; resolving this build's offsets…"
        access.progress = max(access.progress, 0.65)
      }
      let offsetsReady =
        emergencyfixfunctiontobereplacedlateronquestionmark()
        || (KernelcacheLoader.fetch() && dlkcache())
      guard offsetsReady else {
        DispatchQueue.main.async {
          let access = AccessController.shared
          access.message = "Could not load offsets; no tweaks changed."
          access.isWorking = false
          L1ghtLog.shared.append("DarkSword could not resolve this build's offsets.")
        }
        return
      }
      let sandboxReady = sbx_escape(ds_get_our_proc()) == 0
      DispatchQueue.main.async {
        let access = AccessController.shared
        access.isReady = sandboxReady
        access.progress = 1
        access.message = sandboxReady
          ? "Access ready. Kernel R/W and RemoteCall tweaks are available."
          : "File access failed; no tweaks changed."
        access.isWorking = false
        L1ghtLog.shared.append(sandboxReady
          ? "Access ready via DarkSword; sandbox escaped."
          : "DarkSword sandbox escape failed.")
      }
    }
  }
}

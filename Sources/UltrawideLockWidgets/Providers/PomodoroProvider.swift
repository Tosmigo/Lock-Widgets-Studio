import AppKit
import Foundation

enum PomodoroPhase: String, Equatable {
    case focus = "FOCUS"
    case shortBreak = "BREAK"
    case stopwatch = "STOPWATCH"
}

struct PomodoroState: Equatable {
    var phase: PomodoroPhase = .focus
    var isRunning: Bool = false
    var remainingSeconds: Int = 25 * 60
    var totalSeconds: Int = 25 * 60
    var elapsedStopwatchSeconds: Int = 0
    var completedSessions: Int = 0

    var progress: Double {
        if phase == .stopwatch {
            return Double(elapsedStopwatchSeconds % 60) / 60.0
        }
        guard totalSeconds > 0 else { return 0 }
        return max(0, min(1, 1.0 - (Double(remainingSeconds) / Double(totalSeconds))))
    }

    var formattedTime: String {
        let secs = phase == .stopwatch ? elapsedStopwatchSeconds : max(0, remainingSeconds)
        let h = secs / 3600
        let m = (secs % 3600) / 60
        let s = secs % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%02d:%02d", m, s)
    }
}

/// Interactive Focus/Break Pomodoro timer and Stopwatch engine keyed per widget instance.
@MainActor
final class PomodoroProvider: ObservableObject {
    @Published var states: [UUID: PomodoroState] = [:]

    func state(for id: UUID, focusMins: Int) -> PomodoroState {
        if let existing = states[id] { return existing }
        let sec = max(1, focusMins) * 60
        return PomodoroState(phase: .focus, isRunning: false, remainingSeconds: sec, totalSeconds: sec)
    }

    func tick(settingsLookup: (UUID) -> (focusMins: Int, breakMins: Int)) {
        for (id, var st) in states where st.isRunning {
            if st.phase == .stopwatch {
                st.elapsedStopwatchSeconds += 1
            } else {
                st.remainingSeconds -= 1
                if st.remainingSeconds <= 0 {
                    NSSound(named: NSSound.Name("Glass"))?.play()
                    let cfg = settingsLookup(id)
                    if st.phase == .focus {
                        st.completedSessions += 1
                        st.phase = .shortBreak
                        st.totalSeconds = max(1, cfg.breakMins) * 60
                        st.remainingSeconds = st.totalSeconds
                    } else {
                        st.phase = .focus
                        st.totalSeconds = max(1, cfg.focusMins) * 60
                        st.remainingSeconds = st.totalSeconds
                    }
                    st.isRunning = false
                }
            }
            states[id] = st
        }
    }

    func toggleRun(id: UUID, focusMins: Int) {
        var st = state(for: id, focusMins: focusMins)
        st.isRunning.toggle()
        states[id] = st
    }

    func reset(id: UUID, focusMins: Int, breakMins: Int) {
        var st = state(for: id, focusMins: focusMins)
        st.isRunning = false
        switch st.phase {
        case .focus:
            st.totalSeconds = max(1, focusMins) * 60
            st.remainingSeconds = st.totalSeconds
        case .shortBreak:
            st.totalSeconds = max(1, breakMins) * 60
            st.remainingSeconds = st.totalSeconds
        case .stopwatch:
            st.elapsedStopwatchSeconds = 0
        }
        states[id] = st
    }

    func switchPhase(id: UUID, to phase: PomodoroPhase, focusMins: Int, breakMins: Int) {
        var st = state(for: id, focusMins: focusMins)
        st.isRunning = false
        st.phase = phase
        switch phase {
        case .focus:
            st.totalSeconds = max(1, focusMins) * 60
            st.remainingSeconds = st.totalSeconds
        case .shortBreak:
            st.totalSeconds = max(1, breakMins) * 60
            st.remainingSeconds = st.totalSeconds
        case .stopwatch:
            st.elapsedStopwatchSeconds = 0
        }
        states[id] = st
    }
}

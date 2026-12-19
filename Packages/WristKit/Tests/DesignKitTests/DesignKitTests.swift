import Foundation
import NoteKit
import SwiftUI
import Testing

@testable import DesignKit

@Suite struct PaletteTests {
  @Test func everyColourHasFourDistinctAppearances() {
    for colour in [
      Palette.accent, Palette.attention, Palette.ask, Palette.followUp, Palette.decision,
    ] {
      let values = [
        colour.value(scheme: .light, contrast: .standard),
        colour.value(scheme: .dark, contrast: .standard),
        colour.value(scheme: .light, contrast: .increased),
        colour.value(scheme: .dark, contrast: .increased),
      ]
      #expect(Set(values).count == 4)
    }
  }

  @Test func theLimeAccentIsTheDesignedValueInEachAppearance() {
    #expect(Palette.accent.value(scheme: .light, contrast: .standard) == RGB(hex: 0x4A6B00))
    #expect(Palette.accent.value(scheme: .dark, contrast: .standard) == RGB(hex: 0xD4FF3A))
    #expect(Palette.accent.value(scheme: .light, contrast: .increased) == RGB(hex: 0x3A5400))
    #expect(Palette.accent.value(scheme: .dark, contrast: .increased) == RGB(hex: 0xE6FF85))
  }

  @Test func increasedContrastMovesAwayFromTheBackground() {
    for colour in [
      Palette.accent, Palette.attention, Palette.ask, Palette.followUp, Palette.decision,
    ] {
      let light = colour.value(scheme: .light, contrast: .standard).luminance
      let lightMore = colour.value(scheme: .light, contrast: .increased).luminance
      let dark = colour.value(scheme: .dark, contrast: .standard).luminance
      let darkMore = colour.value(scheme: .dark, contrast: .increased).luminance
      #expect(lightMore < light)
      #expect(darkMore > dark)
    }
  }

  @Test func textColoursReadOnTheirBackgrounds() {
    // HIG: 4.5:1 for text up to 17 pt, on white (light) and black (dark).
    for colour in [
      Palette.accent, Palette.attention, Palette.ask, Palette.followUp, Palette.decision,
    ] {
      #expect(colour.value(scheme: .light, contrast: .standard).contrast(with: .white) >= 4.5)
      #expect(colour.value(scheme: .dark, contrast: .standard).contrast(with: .black) >= 4.5)
    }
  }

  @Test func theAccentReadsOnEveryGroupedSurface() {
    // Light: white and systemGroupedBackground; dark: black and
    // secondarySystemGroupedBackground. Increased contrast asks 7:1.
    for (scheme, surfaces) in [
      (ColorScheme.light, [RGB.white, RGB(hex: 0xF2F2F7)]),
      (.dark, [RGB.black, RGB(hex: 0x1C1C1E)]),
    ] {
      for surface in surfaces {
        #expect(
          Palette.accent.value(scheme: scheme, contrast: .standard).contrast(with: surface) >= 4.5)
        #expect(
          Palette.accent.value(scheme: scheme, contrast: .increased).contrast(with: surface) >= 7)
      }
    }
  }

  @Test func blackTextReadsOnTheLimeFillInEveryAppearance() {
    for scheme in [ColorScheme.light, .dark] {
      #expect(
        Palette.accentFill.value(scheme: scheme, contrast: .standard).contrast(with: .black) >= 4.5)
      #expect(
        Palette.accentFill.value(scheme: scheme, contrast: .increased).contrast(with: .black) >= 7)
    }
  }

  @Test func noKindColourIsTheAccentsHue() {
    // Lime marks Commitments; every other kind keeps 30 degrees of hue away.
    func hue(_ colour: RGB) -> Double {
      let maximum = max(colour.red, colour.green, colour.blue)
      let minimum = min(colour.red, colour.green, colour.blue)
      let delta = maximum - minimum
      guard delta > 0 else { return 0 }
      let degrees: Double =
        switch maximum {
        case colour.red:
          60 * ((colour.green - colour.blue) / delta).truncatingRemainder(dividingBy: 6)
        case colour.green: 60 * ((colour.blue - colour.red) / delta + 2)
        default: 60 * ((colour.red - colour.green) / delta + 4)
        }
      return degrees < 0 ? degrees + 360 : degrees
    }
    for scheme in [ColorScheme.light, .dark] {
      let lime = hue(Palette.accent.value(scheme: scheme, contrast: .standard))
      for kind in [Palette.ask, Palette.followUp, Palette.decision] {
        let distance = abs(hue(kind.value(scheme: scheme, contrast: .standard)) - lime)
        #expect(min(distance, 360 - distance) >= 30)
      }
    }
  }
}

@Suite struct MotionPolicyTests {
  @Test func animatesStateChangesByDefault() {
    let policy = MotionPolicy(reduceMotion: false)
    #expect(policy.animation(.state) == Motion.state)
    #expect(policy.animation(.feedback) == Motion.feedback)
    #expect(policy.playsSymbolEffects)
    #expect(policy.zoomsIntoNotes)
  }

  @Test func reduceMotionCrossFadesInsteadOfMoving() {
    let policy = MotionPolicy(reduceMotion: true)
    #expect(policy.animation(.state) == Motion.crossFade)
    #expect(policy.animation(.feedback) == nil)
    #expect(policy.animation(.level) == nil)
    #expect(!policy.playsSymbolEffects)
    #expect(!policy.zoomsIntoNotes)
  }
}

@Suite struct VoiceRingTests {
  @Test func theRingSwellsWithTheLevel() {
    let quiet = VoiceRing.lineWidth(level: 0, presentation: .live)
    let loud = VoiceRing.lineWidth(level: 1, presentation: .live)
    #expect(quiet == VoiceRing.baseLineWidth)
    #expect(loud == VoiceRing.baseLineWidth + VoiceRing.swell)
    #expect(VoiceRing.lineWidth(level: 0.5, presentation: .live) > quiet)
  }

  @Test func levelsOutsideZeroToOneAreClamped() {
    #expect(VoiceRing.lineWidth(level: -3, presentation: .live) == VoiceRing.baseLineWidth)
    #expect(
      VoiceRing.lineWidth(level: 7, presentation: .live)
        == VoiceRing.baseLineWidth + VoiceRing.swell)
  }

  @Test func aRingAtRestDoesNotSwell() {
    for presentation in [LevelPresentation.stepped, .resting] {
      #expect(VoiceRing.lineWidth(level: 1, presentation: presentation) == VoiceRing.baseLineWidth)
    }
  }

  @Test func thePresentationFollowsReduceMotionAndAlwaysOn() {
    #expect(LevelPresentation(reduceMotion: false, luminanceReduced: false) == .live)
    #expect(LevelPresentation(reduceMotion: true, luminanceReduced: false) == .stepped)
    #expect(LevelPresentation(reduceMotion: false, luminanceReduced: true) == .resting)
    #expect(LevelPresentation(reduceMotion: true, luminanceReduced: true) == .resting)
  }

  @Test func steppedLevelsMoveInQuarters() {
    #expect(VoiceRing.steppedLevel(0.1) == 0)
    #expect(VoiceRing.steppedLevel(0.3) == 0.25)
    #expect(VoiceRing.steppedLevel(0.99) == 0.75)
    #expect(VoiceRing.steppedLevel(1) == 1)
  }
}

@Suite struct UndoDrainTests {
  @Test func theRingDrainsAcrossTheUndoWindow() {
    let until = Date(timeIntervalSince1970: 100)
    let drain = UndoDrain(until: until, window: 3)
    #expect(drain.remaining(at: until.addingTimeInterval(-3)) == 1)
    #expect(drain.remaining(at: until.addingTimeInterval(-1.5)) == 0.5)
    #expect(drain.remaining(at: until) == 0)
    #expect(drain.remaining(at: until.addingTimeInterval(5)) == 0)
    #expect(drain.remaining(at: until.addingTimeInterval(-10)) == 1)
  }

  @Test func theCountdownRoundsUpToWholeSeconds() {
    let until = Date(timeIntervalSince1970: 100)
    let drain = UndoDrain(until: until, window: 3)
    #expect(drain.secondsLeft(at: until.addingTimeInterval(-2.2)) == 3)
    #expect(drain.secondsLeft(at: until.addingTimeInterval(-0.1)) == 1)
    #expect(drain.secondsLeft(at: until) == 0)
  }
}

@Suite struct ElapsedTimeTests {
  @Test func showsMinutesAndSecondsWhileLookedAt() {
    #expect(ElapsedTime.text(seconds: 0, luminanceReduced: false) == "0:00")
    #expect(ElapsedTime.text(seconds: 75, luminanceReduced: false) == "1:15")
    #expect(ElapsedTime.text(seconds: 3_725, luminanceReduced: false) == "1:02:05")
  }

  @Test func alwaysOnShowsWholeMinutesOnly() {
    #expect(ElapsedTime.text(seconds: 59, luminanceReduced: true) == "<1 min")
    #expect(ElapsedTime.text(seconds: 75, luminanceReduced: true) == "1 min")
    #expect(ElapsedTime.text(seconds: 3_725, luminanceReduced: true) == "1 h 2 min")
  }
}

@Suite struct SemanticsTests {
  let english = Locale(identifier: "en")

  @Test func onlyARecordingUsesTheMicrophoneRed() {
    for status in NoteStatus.allCases {
      let indicator = StatusIndicator(status: status, locale: english)
      #expect((indicator?.tone == .live) == (status == .recording))
    }
  }

  @Test func aReadyNoteHasNoStatusIndicator() {
    #expect(StatusIndicator(status: .ready) == nil)
  }

  @Test func aFailedNoteAsksForAttentionWithAGlyphAndAWord() throws {
    let status = try #require(StatusIndicator(status: .failed, locale: english))
    #expect(status.tone == .attention)
    #expect(status.systemImage == "exclamationmark.triangle.fill")
    #expect(status.title == NoteStatus.failed.wearerLabel(in: english))
  }

  @Test func waitingStatusesWaitQuietly() throws {
    for status in [NoteStatus.syncing, .queued, .processing] {
      let indicator = try #require(StatusIndicator(status: status, locale: english))
      #expect(indicator.tone == .waiting)
      #expect(indicator.title == status.wearerLabel(in: english))
    }
  }

  @Test func aNoteShowsWhatTheWearerOwesFirstAndEveryKindOnce() {
    #expect(ItemKind.actionable.first == .commitment)
    let order = ItemKind.actionable + ItemKind.reference
    #expect(order.count == ItemKind.allCases.count)
    #expect(Set(order) == Set(ItemKind.allCases))
  }

  @Test func everyModeHasAGlyph() {
    #expect(Set(Mode.allCases.map(\.systemImage)).count == 3)  // auto shares Memo's
    #expect(Mode.auto.systemImage == Mode.memo.systemImage)
  }

  @Test func theWearersItemKindsAreToldApartByGlyph() {
    let kinds: [ItemKind] = [.commitment, .ask, .followUp, .decision, .keyPoint]
    #expect(Set(kinds.map(\.systemImage)).count == kinds.count)
  }
}

@Suite struct WatchStyleTests {
  @Test func stateWashIsTheDefault() {
    #expect(WatchStyle.default == .stateWash)
    #expect(WatchStyle(rawValue: "stateWash") == .stateWash)
  }

  @Test func theStateWashColoursEachStateAndKeepsRecordingBlack() {
    let style = WatchStyle.stateWash
    #expect(style.wash(for: .home) == Palette.Wash.lime)
    #expect(style.wash(for: .undo) == Palette.Wash.lime)
    #expect(style.wash(for: .paused) == Palette.Wash.grey)
    #expect(style.wash(for: .failed) == Palette.Wash.attention)
    #expect(style.wash(for: .page(.commitment)) == Palette.Wash.lime)
    #expect(style.wash(for: .page(.ask)) == Palette.Wash.ask)
    #expect(style.wash(for: .recording) == nil)
    #expect(style.wash(for: .neutral) == nil)
  }

  @Test func onlyTheStateWashColoursBackgrounds() {
    let scenes: [WatchScene] = [.home, .recording, .paused, .undo, .failed, .page(.decision)]
    for style in [WatchStyle.instrument, .bigNumbers] {
      for scene in scenes { #expect(style.wash(for: scene) == nil) }
    }
  }

  @Test func whiteTextReadsOnEveryWash() {
    for wash in Palette.Wash.all {
      #expect(wash.contrast(with: .white) >= 4.5)
    }
  }

  @Test func theLimeRingStandsOutOnItsWash() {
    // The wash stays near black so the ring and Record glyph carry the lime.
    let lime = Palette.accent.value(scheme: .dark, contrast: .standard)
    #expect(lime.contrast(with: Palette.Wash.lime) >= 7)
  }

  @Test func theWearersSettingsWin() {
    func presentation(contrast: Bool = false, transparency: Bool = false, alwaysOn: Bool = false)
      -> WashPresentation
    {
      WashPresentation(
        style: .stateWash, scene: .home, increasedContrast: contrast,
        reduceTransparency: transparency, luminanceReduced: alwaysOn)
    }
    #expect(presentation() == .gradient(Palette.Wash.lime))
    #expect(presentation(contrast: true) == .black)
    #expect(presentation(transparency: true) == .flat(Palette.Wash.lime))
    #expect(
      presentation(alwaysOn: true)
        == .dimmed(Palette.Wash.lime, opacity: WashPresentation.alwaysOnOpacity))
  }

  @Test func stylesDifferInRingAndType() {
    #expect(WatchStyle.instrument.ring.lineWidth < WatchStyle.stateWash.ring.lineWidth)
    #expect(WatchStyle.bigNumbers.ring.lineWidth > WatchStyle.stateWash.ring.lineWidth)
    #expect(WatchStyle.bigNumbers.ring.diameter < WatchStyle.stateWash.ring.diameter)
    #expect(WatchStyle.bigNumbers.type.elapsed == .largeTitle)
    #expect(WatchStyle.bigNumbers.controlSize == .large)
    #expect(WatchStyle.bigNumbers.toolbarOverhang > 0)
    #expect(WatchStyle.stateWash.toolbarOverhang == 0)
    #expect(WatchStyle.instrument.type == WatchStyle.stateWash.type)
  }

  @Test func theControlFillsTheRingButForAHairline() {
    #expect(WatchStyle.stateWash.ring.controlDiameter(inRing: 100) == 64)
    #expect(WatchStyle.bigNumbers.ring.controlDiameter(inRing: 80) == 42)
    #expect(WatchStyle.stateWash.ring.controlDiameter(inRing: 10) == 0)
  }

  @Test func aStyledRingSwellsFromItsOwnStroke() {
    #expect(VoiceRing.lineWidth(level: 0, presentation: .live, base: 7) == 7)
    #expect(VoiceRing.lineWidth(level: 1, presentation: .live, base: 2) == 2 + VoiceRing.swell)
  }

  @Test func styleNamesAreInEnglishAndVietnamese() {
    let english = Locale(identifier: "en")
    let vietnamese = Locale(identifier: "vi")
    #expect(WatchStyle.stateWash.name(in: english) == "State wash")
    for style in WatchStyle.allCases {
      #expect(style.name(in: vietnamese) != style.name(in: english))
    }
  }
}

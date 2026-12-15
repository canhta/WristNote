# Apple's current design language, and the SwiftUI APIs WristNote uses for it

Researched 2026-12-15 for the redesign (#52), on iOS 27 and watchOS 27. Sources:

- Human Interface Guidelines pages, read in their JSON form (`https://developer.apple.com/tutorials/data/design/human-interface-guidelines/<slug>.json`). Links below go to the normal pages.
- WWDC25 and WWDC26 session transcripts from `developer.apple.com/videos/play/...`.
- SwiftUI reference pages, through context7 (`/websites/developer_apple_swiftui`).

Quotes are verbatim. **UNVERIFIED** marks anything no primary source confirmed. Rules already in `apple-hig.md` (control sizes, contrast ratios, VoiceOver, Double Tap) are not repeated here.

## Liquid Glass and materials

[materials](https://developer.apple.com/design/human-interface-guidelines/materials), [Meet Liquid Glass (WWDC25 219)](https://developer.apple.com/videos/play/wwdc2025/219/), [Get to know the new design system (WWDC25 356)](https://developer.apple.com/videos/play/wwdc2025/356/)

- Liquid Glass "forms a distinct functional layer for controls and navigation elements … that floats above the content layer."
- "Don't use Liquid Glass in the content layer." The exception is controls "with a transient interactive element like sliders and toggles."
- "Use Liquid Glass effects sparingly." On custom controls, "Limit these effects to the most important functional elements in your app."
- Two variants. Regular "blurs and adjusts the luminosity of background content"; "Most system components use this variant." Clear is "highly translucent" and only for "components that float above media backgrounds", with a 35% dimming layer over bright content. The variants "should never be mixed" (WWDC25 219).
- "always avoid glass on glass … use fills, transparency, and vibrancy for the top elements" (WWDC25 219).
- Tint: "Tinting should only be used to bring emphasis to primary elements and actions in the UI … Avoid tinting all your elements … If you want to imbue color into your app, do it in the content layer instead" (WWDC25 219).
- Accessibility comes built in: Reduce Transparency makes glass "frostier", Increase Contrast makes elements "predominantly black or white … with a contrasting border", and Reduce Motion "decreases the intensity of some effects and disables any elastic properties" (WWDC25 219). Custom drawing (our washes, gradients) gets none of this and must check the settings itself.
- watchOS: "Use materials to provide context in a full-screen modal view … Avoid removing or replacing material backgrounds for modal sheets." Toolbar buttons get Liquid Glass automatically ([buttons#watchOS](https://developer.apple.com/design/human-interface-guidelines/buttons#watchOS)).
- watchOS 27 refines the glass ("more dark edges and dark speculars, improved separation of content as it scrolls"), and apps on the watchOS 10 design get it "automatically". There is no user glass slider on Watch ([watchOS Group Lab, WWDC26 8014](https://developer.apple.com/videos/play/wwdc2026/8014/)).
- Apps pick up the refined 2027 glass "without having to change a single line of code". The iOS glass slider adjusts tint ([What's new in SwiftUI, WWDC26 269](https://developer.apple.com/videos/play/wwdc2026/269/)).
- In the SwiftUI Group Lab ([WWDC26 8120](https://developer.apple.com/videos/play/wwdc2026/8120/)), toolbar and navigation buttons pick up glass automatically. Glass in a content area that nothing scrolls under brings no benefit. This is summarised from a search result over the lab transcript: **UNVERIFIED** wording.

For WristNote: glass only on the Watch record control, toolbars and the iPhone's floating controls. Note rows, Items, Flagged Marks and the transcript stay in the content layer, as solid grouped surfaces.

## Shape: concentricity and capsules

[WWDC25 356](https://developer.apple.com/videos/play/wwdc2025/356/)

- Three shape types: "fixed shapes have a constant corner radius. Capsules use a radius that's half the height of the container. And concentric shapes calculate their radius by subtracting padding from the parent's."
- The capsule "naturally supports concentricity … Capsules bring focus and clarity to touch-friendly layouts."
- "keep an eye out for corners that feel too pinched— or flared … Its shape probably needs to be concentric."
- "Instead of relying on decoration, hierarchy should be expressed through layout and grouping." Customised bar backgrounds and borders are now "unnecessary".
- Scroll edge effects "are not decorative … shouldn't be used where there aren't any floating UI elements."
- Typography is "bolder and left-aligned to improve readability in key moments like alerts and onboarding."

For WristNote: buttons are capsules. Cards use one fixed radius, and anything nested inside them uses a radius reduced by the padding.

## Colour

[color](https://developer.apple.com/design/human-interface-guidelines/color), [color#Liquid-Glass-color](https://developer.apple.com/design/human-interface-guidelines/color#Liquid-Glass-color), [color#watchOS](https://developer.apple.com/design/human-interface-guidelines/color#watchOS)

- "If you define a custom color, make sure to supply light and dark variants, and an increased contrast option for each variant."
- "Apply color sparingly to the Liquid Glass material … reserve it for elements that truly benefit from emphasis, such as status indicators or primary actions … apply color to the background rather than to symbols or text."
- "in apps with primarily monochromatic content or backgrounds, choosing your brand color as the app accent color can be an effective way to tailor your app experience and reflect your company's identity."
- watchOS: "Use background color when you have something to communicate, rather than as a solely visual flourish. Avoid using full-screen background color in views that are likely to remain onscreen for long periods of time, such as in a workout or audio-playing app."
- watchOS complications may be drawn in "tinted mode instead of full color".
- The WWDC25 system colours were "adjusted … across Light, Dark and Increased Contrast appearances" to work with Liquid Glass (WWDC25 356).

For WristNote: one brand accent, a custom colour with all four variants. Red only for "the microphone is live". No full-screen red during a Recording; red goes on the control and the level meter.

## Typography

[typography](https://developer.apple.com/design/human-interface-guidelines/typography)

- SF Pro, SF Compact and others come "in rounded variants you can use to coordinate text with the appearance of soft or rounded UI elements, or to provide an alternative typographic voice."
- watchOS: "SF Compact is the system font in watchOS … In complications, watchOS uses SF Compact Rounded."
- Emphasised variants via `bold()` (medium, semibold, bold or heavy by style).

For WristNote: system text styles everywhere so Dynamic Type works. The rounded design is used only for numerals that represent live time (elapsed time, durations), matching complications and Workout. Reading text stays in the default design.

## Motion

[motion](https://developer.apple.com/design/human-interface-guidelines/motion)

- "Add motion purposefully … Don't add motion for the sake of adding motion."
- "Make motion optional … avoid using it as the only way to communicate important information … supplement visual feedback by also using alternatives like haptics."
- "Aim for brevity and precision in feedback animations."
- "In apps, generally avoid adding motion to UI interactions that occur frequently."
- "Let people cancel motion … don't make people wait for an animation to complete."
- watchOS: "All layout- and appearance-based animations automatically include built-in easing … You can't turn off or customize easing" (WatchKit; SwiftUI springs are ours to choose).
- Always On: "Gracefully transition motion to a resting state; don't stop it instantly." Keep updates "infrequent, subtle" and "Maintain a consistent layout" ([always-on](https://developer.apple.com/design/human-interface-guidelines/always-on)).
- Reduce Motion: cut "automatic and repetitive animations, including zooming, scaling, and peripheral motion" ([accessibility](https://developer.apple.com/design/human-interface-guidelines/accessibility), quoted in `apple-hig.md`).

## SF Symbols and their animations

[sf-symbols#Animations](https://developer.apple.com/design/human-interface-guidelines/sf-symbols#Animations)

- Rendering modes: monochrome, hierarchical, palette, multicolor. "Confirm that a symbol's rendering mode works well in every context."
- Variable colour: "represent a characteristic that can change over time — like capacity or strength … use variable color to communicate change — don't use it to communicate depth."
- Bounce "can help communicate that an action occurred." Pulse communicates "ongoing activity." **Breathe**: "signal that an activity is taking place, like an ongoing recording session." Replace and Magic Replace change "state." Draw On/Off (SF Symbols 7) conveys progress.
- "Apply symbol animations judiciously … Consider your app's tone."

For WristNote: Breathe on the recording indicator, Bounce when a Mark is placed, Replace between record/stop glyphs, Draw On for the "Note ready" checkmark.

## Haptics

[playing-haptics](https://developer.apple.com/design/human-interface-guidelines/playing-haptics)

- "Use system-provided haptic patterns according to their documented meanings."
- "build a clear, causal relationship between each haptic and the action that causes it."
- "Prefer using haptics to complement other feedback … match the intensity and sharpness of a haptic with the intensity and sharpness of the animation it accompanies."
- "Avoid overusing haptics."
- "Ensure that haptic vibrations don't disrupt experiences involving device features like … the microphone." (WristNote already plays Watch haptics during a Recording; they are short, transient taps.)
- watchOS has its own set of named haptics (`WKHapticType`). WristNote's mapping lives in `Apps/Watch/RecordingHaptic.swift`.

## App icons

[app-icons](https://developer.apple.com/design/human-interface-guidelines/app-icons), [Create icons with Icon Composer (WWDC25 361)](https://developer.apple.com/videos/play/wwdc2025/361/)

- "iOS, iPadOS, macOS, and watchOS app icons include a background layer and one or more foreground layers … These icons take on Liquid Glass attributes like specular highlights, refraction, and translucency."
- "Provide your icon in the Icon Composer format for more flexibility and control. If you provide a bitmap image instead, the system attempts to segment your icon."
- "Produce appropriately shaped, unmasked layers … For visionOS and watchOS, provide square layers so the system can create the circular icon shape."
- "Embrace simplicity … express it in a simple, unique way with a minimal number of shapes. Prefer a simple background, such as a solid color or gradient."
- "Let the system handle blurring and other visual effects … no need to include specular highlights, drop shadows … glows."
- Prefer vector layers (SVG); "never include the rounded rectangle or circle mask"; Icon Composer annotates "default, dark and mono" (WWDC25 361).
- watchOS: "Avoid using black for your icon's background."

## Watch surfaces

- Controls exist on watchOS since 26, in Control Center, the Smart Stack and the Action button. They "provide a symbol, title, tint color" ([What's new in watchOS 26, WWDC25 334](https://developer.apple.com/videos/play/wwdc2025/334/)).
- Always On: hide sensitive information; "dim nonessential content" ([always-on](https://developer.apple.com/design/human-interface-guidelines/always-on)).

## SwiftUI APIs used by the redesign

From the SwiftUI reference (context7, `/websites/developer_apple_swiftui`). All are available on iOS 26 / watchOS 26 or earlier, so on our iOS 27 / watchOS 27 minimum.

| API | Signature / use | Source |
|---|---|---|
| `glassEffect(_:in:)` | `func glassEffect(_ glass: Glass = .regular, in shape: some Shape = DefaultGlassEffectShape()) -> some View`. Default shape is a capsule | [glassEffect(_:in:)](https://developer.apple.com/documentation/swiftui/view/glasseffect(_:in:)) |
| `GlassEffectContainer`, `glassEffectID(_:in:)` | combine glass shapes so they morph during transitions | [Applying Liquid Glass to custom views](https://developer.apple.com/documentation/swiftui/applying-liquid-glass-to-custom-views) |
| `.buttonStyle(.glass)`, `.buttonStyle(.glassProminent)` | system glass buttons; prominent takes the tint | [PrimitiveButtonStyle](https://developer.apple.com/documentation/swiftui/primitivebuttonstyle) |
| `symbolEffect(_:options:value:)` | discrete effect (bounce) each time `value` changes | [symbolEffect(_:options:value:)](https://developer.apple.com/documentation/swiftui/view/symboleffect(_:options:value:)) |
| `symbolEffect(_:options:isActive:)` | indefinite effect (breathe, pulse) while active | [symbolEffect(_:options:isActive:)](https://developer.apple.com/documentation/swiftui/view/symboleffect(_:options:isactive:)) |
| `contentTransition(.numericText(countsDown:))` | digit-by-digit transition for numeric `Text` | [numericText(countsDown:)](https://developer.apple.com/documentation/swiftui/contenttransition/numerictext(countsdown:)) |
| `sensoryFeedback(trigger:_:)` | returns a `SensoryFeedback` (or nil) per state transition | [sensoryFeedback(trigger:_:)](https://developer.apple.com/documentation/swiftui/view/sensoryfeedback(trigger:_:)) |
| `matchedTransitionSource(id:in:)` + `navigationTransition(.zoom(sourceID:in:))` | zoom from a list row into its detail | [zoom(sourceID:in:)](https://developer.apple.com/documentation/swiftui/navigationtransition/zoom(sourceid:in:)) |
| `containerBackground(_:for: .navigation)` | a background that fills a navigation container (watchOS state tint) | [containerBackground(_:for:)](https://developer.apple.com/documentation/swiftui/view/containerbackground(_:for:)) |
| `@Environment(\.accessibilityReduceMotion)`, `\.accessibilityReduceTransparency`, `\.colorSchemeContrast` | the settings our custom motion and washes must honour | SwiftUI `EnvironmentValues` |

`TimelineView`, `PhaseAnimator`, `KeyframeAnimator`, `MeshGradient` and `scrollTransition` were considered but not used. The live level comes from real audio samples, so it needs no timeline. Repeating animations are what Reduce Motion asks us to remove. A mesh gradient behind content is decoration the HIG asks us to keep out of long-lived Watch views.

## Best-in-class apps

The visual study of Voice Memos, Journal, Fitness, Health, Things 3, Granola, Otter, Gentler Streak, Flighty and others lives outside the repo with the screenshots (third-party images are not committed). Its conclusions are folded into `DESIGN.md`:

- one accent used in few places;
- red only for a live microphone;
- the live input level drawn from real audio;
- live numbers at display size in a rounded face;
- status as glyph + word + colour;
- notes that read like documents.

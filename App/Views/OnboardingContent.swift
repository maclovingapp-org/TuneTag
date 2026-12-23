import MaclovingOnboarding
import SwiftUI

/// First-run pages, built with the shared MaclovingOnboarding template. Three pages, one job each.
enum OnboardingContent {
    @MainActor @OnboardingBuilder
    static func pages() -> [OnboardingPage] {
        OnboardingPage.welcome(
            title: "Welcome to TuneTag",
            message: "Edit the titles, artists, artwork, lyrics and file names of your music, one song or a whole library at a time.",
            items: [
                OnboardingItem(symbol: "waveform", title: "Your formats",
                               detail: "MP3, M4A, FLAC, Ogg, Opus, WAV, AIFF, APE, WMA, DSD and more."),
                OnboardingItem(symbol: "sparkle.magnifyingglass", title: "Look up albums",
                               detail: "Fill in tags and artwork from MusicBrainz."),
                OnboardingItem(symbol: "wand.and.sparkles", title: "Change many files at once",
                               detail: "Rename, number, clean up and replace text, with a preview of every file."),
            ]
        )
        OnboardingPage.features(
            title: "How It Works",
            message: nil,
            symbol: OnboardingSymbol("list.bullet"),
            items: [
                OnboardingItem(symbol: "plus", title: "Add files or folders",
                               detail: "Drop them on the window, or choose Edit Tags in TuneTag from Finder’s Services menu."),
                OnboardingItem(symbol: "pencil", title: "Edit",
                               detail: "Double-click a cell, or select several files and use the inspector. Changes show in your accent color."),
                OnboardingItem(symbol: "square.and.arrow.down", title: "Save",
                               detail: "Files change only when you save. History can put back the old tags and names."),
            ]
        )
        OnboardingPage.choices(
            title: "A Few Choices",
            message: "You can change these later in Settings.",
            symbol: OnboardingSymbol("gearshape", tint: .gray),
            toggles: [
                OnboardingToggle("Include subfolders", detail: "When you add a folder.",
                                 isOn: Bindable(AppSettings.shared).includeSubfolders),
                OnboardingToggle("Keep modification dates", detail: "Saving tags won’t change a file’s date in Finder.",
                                 isOn: Bindable(AppSettings.shared).writing.preserveModificationDate),
            ]
        )
    }
}

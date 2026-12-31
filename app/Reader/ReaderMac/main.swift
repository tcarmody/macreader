import ReaderKit
import SwiftUI

// The Mac app's entry point. Everything else is in ReaderKit, the library
// target the iOS app builds from too; this target exists because SwiftPM
// needs an executable to wrap into Reader.app.
RSSReaderApp.main()

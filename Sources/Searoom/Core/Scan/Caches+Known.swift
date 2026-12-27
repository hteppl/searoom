/// Caches the app knows by name. To support one more, add a line here.
extension Caches {
    /// A cache with a fixed place.
    struct Known: Sendable {
        /// Relative to the home folder.
        let path: String
        let name: String
        /// Text key: how it comes back.
        let back: String
        let verdict: Verdict
        /// Must be closed before deleting. Empty when nothing has to be.
        let app: String

        init(_ path: String, _ name: String, _ back: String, _ verdict: Verdict = .safe, app: String = "") {
            self.path = path
            self.name = name
            self.back = back
            self.verdict = verdict
            self.app = app
        }
    }

    static let known = [
        Known("Library/Caches/Google/Chrome", "Google Chrome", "back.browser", app: "Google Chrome"),
        Known("Library/Caches/Firefox", "Firefox", "back.browser", app: "Firefox"),
        Known("Library/Caches/go-build", "Go build", "back.rebuild"),
        Known("go/pkg/mod", "Go modules", "back.download"),
        Known("Library/Caches/gopls", "gopls", "back.rebuild"),
        Known("Library/Caches/golangci-lint", "golangci-lint", "back.rebuild"),
        Known("Library/Caches/staticcheck", "staticcheck", "back.rebuild"),
        Known(".npm/_cacache", "npm", "back.download"),
        Known(".npm/_npx", "npx", "back.download"),
        Known("Library/Caches/Yarn", "Yarn", "back.download"),
        Known(".yarn/berry/cache", "Yarn Berry", "back.download"),
        Known("Library/pnpm/store", "pnpm", "back.download"),
        Known("Library/Caches/pnpm", "pnpm metadata", "back.download"),
        Known(".bun/install/cache", "Bun", "back.download"),
        Known("Library/Caches/deno", "Deno", "back.download"),
        Known("Library/Caches/node-gyp", "node-gyp", "back.download"),
        Known(".cmake-js", "cmake-js", "back.download"),
        Known("Library/Caches/typescript", "TypeScript", "back.download"),
        Known("Library/Caches/electron", "Electron", "back.download"),
        Known("Library/Caches/Cypress", "Cypress", "back.download"),
        Known("Library/Caches/ms-playwright", "Playwright", "back.playwright", .review),
        Known(".cache/puppeteer", "Puppeteer", "back.download"),
        Known(".cache/prisma", "Prisma", "back.download"),
        Known("Library/Caches/pip", "pip", "back.download"),
        Known(".cache/uv", "uv", "back.download"),
        Known("Library/Caches/pypoetry/cache", "Poetry", "back.download"),
        Known("Library/Caches/pypoetry/artifacts", "Poetry artifacts", "back.download"),
        Known("Library/Caches/virtualenv", "virtualenv", "back.download"),
        Known("Library/Caches/puccinialin", "Rust for pip builds (puccinialin)", "back.download"),
        Known(".cache/pre-commit", "pre-commit", "back.download"),
        Known(".cache/huggingface", "Hugging Face", "back.models", .review),
        Known(".cache/torch", "PyTorch Hub", "back.models", .review),
        Known(".ollama/models", "Ollama", "back.models", .review),
        Known("Library/Caches/Homebrew", "Homebrew", "back.download"),
        Known(".cargo/registry", "Cargo", "back.download"),
        Known(".cargo/git", "Cargo git", "back.download"),
        Known(".gradle/caches", "Gradle", "back.download"),
        Known(".m2/repository", "Maven", "back.m2", .review),
        Known(".cache/zig", "Zig", "back.rebuild"),
        Known(".platformio/.cache", "PlatformIO", "back.download"),
        Known("Library/Caches/CocoaPods", "CocoaPods", "back.download"),
        Known("Library/Developer/Xcode/DerivedData", "Xcode DerivedData", "back.rebuild", app: "Xcode"),
        Known("Library/Developer/CoreSimulator/Caches", "iOS Simulator", "back.rebuild", app: "Simulator"),
        Known("Library/Developer/Xcode/iOS DeviceSupport", "Xcode DeviceSupport", "back.download", app: "Xcode"),
        Known("Library/Developer/Xcode/Archives", "Xcode Archives", "back.archives", .review),
    ]

    /// Folders Chromium-based apps recreate on their own.
    static let chromium = [
        "Cache", "Code Cache", "GPUCache", "CachedData", "DawnCache", "DawnGraphiteCache", "DawnWebGPUCache",
        "ShaderCache", "GrShaderCache",
    ]
    static let appNames = ["Code": "Visual Studio Code", "discord": "Discord"]

    /// Parts of a JetBrains cache that hold nothing written by a person. LocalHistory is deliberately absent,
    /// and so is jcef_cache: it keeps sign-ins of the browser built into the IDE.
    static let jetBrains = [
        "caches", "index", "vcs-log", "vcs-users", "python_stubs", "extResources", "splash",
        "tmp", "stat", "global-model-cache", "full-line", "fileHistory",
    ]
    static let jetBrainsApps = [
        "IntelliJIdea": "IntelliJ IDEA", "IdeaIC": "IntelliJ IDEA CE", "PyCharmCE": "PyCharm CE",
    ]
}

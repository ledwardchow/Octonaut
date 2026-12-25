import SwiftUI

struct RedditLoginAccountHelpView: View {
    static let passwordResetURL = URL(string: "https://www.reddit.com/password/")!

    var body: some View {
        Link(destination: Self.passwordResetURL) {
            Label("Forgot password?", systemImage: "arrow.up.right")
                .foregroundStyle(.tint)
        }
        .buttonStyle(.bordered)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

enum OctonautLoadState: Sendable, Equatable {
    case idle
    case loading
    case loaded
    case empty
    case failed(String)
    case loginRequired

    static func failure(_ error: Error) -> Self {
        if let error = error as? RedditClientError, error == .anonymousAccessBlocked {
            return .loginRequired
        }
        return .failed(error.localizedDescription)
    }
}

struct RedditLoginWelcomeView: View {
    let anonymousRequestsBlocked: Bool
    let onSignIn: () -> Void
    let onDismiss: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var showingAnonymousBlockAlert = false
    @ScaledMetric(relativeTo: .largeTitle) private var iconSize = 112
    @ScaledMetric(relativeTo: .largeTitle) private var titleSize = 30

    init(anonymousRequestsBlocked: Bool = false, onSignIn: @escaping () -> Void, onDismiss: @escaping () -> Void) {
        self.anonymousRequestsBlocked = anonymousRequestsBlocked
        self.onSignIn = onSignIn
        self.onDismiss = onDismiss
    }

    private var actionColor: Color {
        colorScheme == .dark
            ? Color(red: 1, green: 156.0 / 255, blue: 101.0 / 255)
            : Color(red: 185.0 / 255, green: 67.0 / 255, blue: 10.0 / 255)
    }

    var body: some View {
        GeometryReader { geometry in
            ScrollView {
                VStack(spacing: 0) {
                    Spacer(minLength: 24)

                    VStack(spacing: 0) {
                        Image("RedditLoginWelcomeIcon")
                            .resizable()
                            .interpolation(.high)
                            .frame(width: iconSize, height: iconSize)
                            .clipShape(RoundedRectangle(cornerRadius: iconSize / 4))
                            .accessibilityHidden(true)
                            .padding(.bottom, 29)

                        Text("Octonaut")
                            .font(.caption.weight(.semibold))
                            .tracking(1.3)
                            .textCase(.uppercase)
                            .foregroundStyle(.secondary)
                            .padding(.bottom, 12)

                        Text("Make yourself\nat home.")
                            .font(.system(size: titleSize, weight: .bold))
                            .tracking(-0.9)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.bottom, 17)

                        Text("Sign in with your Reddit account to see your communities, saved posts and conversations.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: 285)
                    }
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)

                    Spacer(minLength: 36)

                    Button(action: onSignIn) {
                        HStack(spacing: 8) {
                            Text("Sign in to Reddit")
                            Image(systemName: "arrow.right")
                                .accessibilityHidden(true)
                        }
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 54)
                        .foregroundStyle(colorScheme == .dark ? Color(red: 40.0 / 255, green: 17.0 / 255, blue: 0) : .white)
                        .background(actionColor, in: RoundedRectangle(cornerRadius: 17))
                    }
                    .buttonStyle(.plain)

                    Button("Not now") {
                        if anonymousRequestsBlocked {
                            showingAnonymousBlockAlert = true
                        } else {
                            onDismiss()
                        }
                    }
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(actionColor)
                    .frame(maxWidth: .infinity, minHeight: 47)
                    .buttonStyle(.plain)
                    .padding(.bottom, 25)
                }
                .padding(.horizontal, 25)
                .frame(maxWidth: 390)
                .frame(minHeight: geometry.size.height)
                .frame(maxWidth: .infinity)
            }
            .scrollIndicators(.hidden)
        }
        .background(.background)
        .alert("Sign in to use Octonaut", isPresented: $showingAnonymousBlockAlert) {
            Button("Sign in to Reddit", action: onSignIn)
            Button("Continue without signing in", action: onDismiss)
        } message: {
            Text("You're being automatically shown a login prompt because Reddit is blocking signed-out requests. Octonaut can't load feeds or posts unless you sign in.")
        }
    }
}

#Preview("Reddit login welcome") {
    RedditLoginWelcomeView(onSignIn: {}, onDismiss: {})
}

struct RedditLoginRequiredView: View {
    @Environment(AppDependencies.self) private var dependencies
    @State private var showingLogin = false
    @State private var didPresentLoginAutomatically = false

    var body: some View {
        ContentUnavailableView {
            Label("Reddit blocked this request", systemImage: "person.crop.circle.badge.exclamationmark")
        } description: {
            Text(RedditClientError.anonymousAccessBlocked.localizedDescription)
        } actions: {
            Button("Log in to Reddit") { showingLogin = true }
                .buttonStyle(.borderedProminent)
        }
        .sheet(isPresented: $showingLogin) {
            #if os(macOS)
            MacRedditLoginView(accounts: dependencies.accounts, anonymousRequestsBlocked: true)
                .frame(minWidth: 720, minHeight: 620)
            #else
            RedditLoginView(accounts: dependencies.accounts, anonymousRequestsBlocked: true)
            #endif
        }
        .onAppear {
            guard !didPresentLoginAutomatically else { return }
            didPresentLoginAutomatically = true
            showingLogin = true
        }
    }
}

#Preview("Anonymous request blocked") {
    RedditLoginRequiredView()
        .environment(AppDependencies.preview())
        .frame(width: 600, height: 420)
}

/// The login page opens only after the user chooses Log In.
private struct LoginRequirementModifier: ViewModifier {
    @Binding var isPresented: Bool
    @Environment(AppDependencies.self) private var dependencies
    @State private var showingLogin = false

    func body(content: Content) -> some View {
        content
            .alert("Login Required", isPresented: $isPresented) {
                Button("Cancel", role: .cancel) {}
                Button("Log In") { showingLogin = true }
            } message: {
                Text("You need to be logged in to use this option.")
            }
            .sheet(isPresented: $showingLogin) {
                #if os(macOS)
                MacRedditLoginView(accounts: dependencies.accounts)
                    .frame(minWidth: 720, minHeight: 620)
                #else
                RedditLoginView(accounts: dependencies.accounts)
                #endif
            }
    }
}

extension View {
    func loginRequiredModal(isPresented: Binding<Bool>) -> some View {
        modifier(LoginRequirementModifier(isPresented: isPresented))
    }
}

struct FeedCommunityFailureNotice: View {
    let failures: [FeedCommunityFailure]
    let retry: () -> Void

    var body: some View {
        if !failures.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Label("Some communities couldn't load", systemImage: "exclamationmark.triangle")
                    .font(.subheadline.weight(.semibold))
                ScrollView {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(failures, id: \.community) { failure in
                            Text("r/\(failure.community): \(failure.message)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 80)
                Button("Retry", action: retry)
                    .buttonStyle(.bordered)
            }
            .padding()
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.bar)
        }
    }
}

struct CommunityMuteMenu: View {
    let community: String
    @Environment(AppDependencies.self) private var dependencies

    var body: some View {
        let settings = dependencies.settings
        if settings.mutedUntil[community.lowercased()] != nil {
            Button("Unmute r/\(community)", systemImage: "speaker.wave.2") {
                settings.muteCommunity(community, until: nil)
            }
        } else {
            Menu("Mute r/\(community) in feeds", systemImage: "speaker.slash") {
                ForEach([1, 24, 168], id: \.self) { hours in
                    Button(hours == 1 ? "1 hour" : hours == 24 ? "24 hours" : "1 week") {
                        settings.muteCommunity(community, until: .now.addingTimeInterval(Double(hours) * 3600))
                    }
                }
            }
        }
    }
}

struct CommunityReadingSettings: View {
    let settings: SettingsStore

    var body: some View {
        if !settings.mutedUntil.isEmpty {
            Section("Muted in combined feeds") {
                ForEach(settings.mutedUntil.keys.sorted(), id: \.self) { name in
                    HStack {
                        VStack(alignment: .leading) {
                            Text("r/\(name)")
                            if let date = settings.mutedUntil[name] {
                                Text("Until \(date.formatted(date: .abbreviated, time: .shortened))")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        Button("Unmute") { settings.muteCommunity(name, until: nil) }
                    }
                }
            }
        }
        if !settings.communityReadOverrides.isEmpty {
            Section("Read posts by community") {
                ForEach(settings.communityReadOverrides.keys.sorted(), id: \.self) { name in
                    HStack {
                        Text("r/\(name)")
                        Spacer()
                        Text(settings.communityReadOverrides[name] == true ? "Hidden" : "Shown")
                            .foregroundStyle(.secondary)
                        Button("Use default") { settings.setHideReadPosts(nil, community: name) }
                    }
                }
            }
        }
    }
}

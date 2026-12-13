import SwiftUI

/// The weather every profile button shows, and Home's row on the Mac.
@MainActor
@Observable
final class EveyWeatherStore {
    static let shared = EveyWeatherStore()

    private(set) var pluginID: String?
    private(set) var forecast: EveyForecast?

    private var loadedFor: String?
    private var loadedAt = Date.distantPast
    private var isLoading = false

    var temperature: String? {
        forecast.map { "\(Int($0.temperature.rounded()))°\($0.fahrenheit ? "F" : "C")" }
    }

    /// Every page has a profile button, so an answer is kept for a while.
    func load(_ session: SessionStore, force: Bool = false) async {
        let account = session.session?.accountID
        if account != loadedFor {
            pluginID = nil
            forecast = nil
        } else if !force, isLoading || Date().timeIntervalSince(loadedAt) < 600 {
            return
        }
        loadedFor = account
        loadedAt = Date()
        isLoading = true
        defer { isLoading = false }
        guard let library = session.library as? EveyLibraryClient else {
            pluginID = nil
            forecast = nil
            return
        }
        pluginID = await library.installedPlugins().weatherID
        guard let pluginID else {
            forecast = nil
            return
        }
        if let place = try? await library.weatherPlace(pluginID: pluginID) {
            forecast = try? await EveyWeatherService.forecast(place)
        }
    }
}

/// The Weather plugin on the Mac's Home, whose sidebar profile button stays as it is.
struct EveyWeatherButton: View {
    @Environment(SessionStore.self) private var session
    @State private var choosingCity = false

    private var weather: EveyWeatherStore { .shared }

    var body: some View {
        HStack {
            if weather.pluginID != nil {
                Button {
                    choosingCity = true
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: weather.forecast?.symbol ?? "cloud.sun")
                            .symbolRenderingMode(.monochrome)
                            .font(.title)
                        VStack(alignment: .leading) {
                            Text(weather.forecast.flatMap { forecast in weather.temperature.map { "\($0) \(forecast.condition)" } } ?? "Weather")
                                .font(.headline)
                            Text(weather.forecast?.city ?? "Choose a city")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(12)
                }
                .buttonStyle(.bordered)
                #if !os(tvOS)
                // White, not the accent color. On Apple TV the system flips it on focus.
                .foregroundStyle(.white)
                .tint(.white)
                #endif
            }
            Spacer()
        }
        .padding(.horizontal)
        // Takes no room in the feed until there is something to show.
        .padding(.top, weather.pluginID == nil ? -28 : 0)
        #if os(tvOS)
        .focusSection()
        #endif
        .task(id: session.session?.accountID) { await weather.load(session) }
        .sheet(isPresented: $choosingCity, onDismiss: { Task { await weather.load(session, force: true) } }) {
            if let pluginID = weather.pluginID {
                WeatherCityView(pluginID: pluginID)
            }
        }
    }
}

struct WeatherCityView: View {
    let pluginID: String

    @Environment(SessionStore.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var place = EveyPlace(city: "", fahrenheit: false)
    @State private var search = ""
    @State private var cities: [EveyCity] = []
    @State private var errorMessage: String?

    private var library: EveyLibraryClient? { session.library as? EveyLibraryClient }

    var body: some View {
        NavigationStack {
            List {
                if let errorMessage {
                    SettingsStatusText(text: errorMessage, isError: true)
                }
                Section("Units") {
                    Toggle("Fahrenheit", isOn: $place.fahrenheit)
                }
                Section(place.city.isEmpty ? "City" : "City: \(place.city)") {
                    ZelefinSettingsTextField("Search for a city", text: $search)
                    Button("Search") {
                        Task { cities = (try? await EveyWeatherService.cities(search)) ?? [] }
                    }
                    .disabled(search.count < 2)
                    ForEach(cities, id: \.self) { city in
                        Button {
                            place = EveyPlace(city: city.name, latitude: city.latitude, longitude: city.longitude, fahrenheit: place.fahrenheit)
                            cities = []
                        } label: {
                            SettingsStackedRow(title: city.name, subtitle: city.region)
                        }
                    }
                }
            }
            .navigationTitle("Weather")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        Task { await save() }
                    }
                    .disabled(place.city.isEmpty)
                }
            }
            .task {
                if let saved = try? await library?.weatherPlace(pluginID: pluginID) { place = saved }
            }
        }
    }

    private func save() async {
        do {
            try await library?.saveWeatherPlace(place, pluginID: pluginID)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

/// A wall of posters and a roulette over the whole library. Library's dice opens it when the Marquee plugin is installed.
struct PickTonightView: View {
    @Environment(SessionStore.self) private var session
    @State private var items: [EveyPublicItem] = []
    @State private var wall: [EveyPublicItem] = []
    @State private var pick: MediaItem?
    @State private var errorMessage: String?

    #if os(tvOS)
    private let width: CGFloat = 220
    #else
    private let width: CGFloat = 110
    #endif

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                if let errorMessage {
                    Text(errorMessage)
                        .foregroundStyle(.secondary)
                } else if items.isEmpty {
                    ProgressView()
                }
                if let pick {
                    NavigationLink {
                        ItemDetailView(item: pick)
                    } label: {
                        VStack(spacing: 8) {
                            poster(pick)
                                .frame(width: width * 1.6, height: width * 2.4)
                            Text(pick.name)
                                .font(.headline)
                        }
                    }
                    .zelefinPosterButton()
                }
                Button {
                    Task { await spin() }
                } label: {
                    Label(pick == nil ? "Pick for Me" : "Spin Again", systemImage: "dice")
                        .padding(.horizontal, 12)
                }
                .buttonStyle(.borderedProminent)
                .disabled(items.isEmpty)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: width), spacing: 16)], spacing: 16) {
                    ForEach(wall) { entry in
                        if let item = entry.mediaItem {
                            NavigationLink {
                                ItemDetailView(item: item)
                            } label: {
                                poster(item)
                                    .aspectRatio(2 / 3, contentMode: .fit)
                            }
                            .zelefinPosterButton()
                        }
                    }
                }
            }
            .padding()
        }
        .navigationTitle("Pick Tonight")
        .background(Color.zelefinPage.ignoresSafeArea())
        .task { await load() }
    }

    private func poster(_ item: MediaItem) -> some View {
        PosterImage(url: session.library?.primaryURL(for: item))
            .clipShape(RoundedRectangle(cornerRadius: 10))
    }

    private func load() async {
        guard items.isEmpty, let library = session.library as? EveyLibraryClient else { return }
        do {
            items = try await library.publicItems()
            wall = Array(items.shuffled().prefix(60))
            if items.isEmpty { errorMessage = "There's nothing in the library yet." }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Runs through a few titles, slowing down, before settling.
    private func spin() async {
        for step in 0 ..< 12 {
            pick = items.randomElement()?.mediaItem
            try? await Task.sleep(for: .milliseconds(60 + step * step * 3))
        }
    }
}

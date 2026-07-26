import CoreLocation
import Foundation
import MapKit

/// Real-place walking navigation via MapKit/CoreLocation — the one
/// deliberate exception to "no cloud calls" (Apple's own routing service).
/// Never touches the camera or GemmaModelClient.
///
/// Requires NSLocationWhenInUseUsageDescription in the app's Info.plist
/// (INFOPLIST_KEY_NSLocationWhenInUseUsageDescription in build settings,
/// alongside the existing camera/mic/speech-recognition keys) — without
/// it, requestWhenInUseAuthorization()/requestLocation() crash immediately.
final class MapNavigator: NSObject, MapNavigating {
    private let locationManager = CLLocationManager()
    private let voiceOutput: VoiceOutputProviding

    private var locationContinuation: ((Result<CLLocation, Error>) -> Void)?
    private var isNavigating = false

    init(voiceOutput: VoiceOutputProviding) {
        self.voiceOutput = voiceOutput
        super.init()
        locationManager.delegate = self
    }

    func startNavigation(to destination: String, completion: @escaping (Result<Void, Error>) -> Void) {
        isNavigating = true
        requestCurrentLocation { [weak self] result in
            guard let self, self.isNavigating else { return }
            switch result {
            case .failure(let error):
                completion(.failure(error))
            case .success(let location):
                self.resolveAndRoute(to: destination, from: location, completion: completion)
            }
        }
    }

    func stopNavigation() {
        isNavigating = false
        locationContinuation = nil
        voiceOutput.stop()
    }

    private func requestCurrentLocation(completion: @escaping (Result<CLLocation, Error>) -> Void) {
        locationContinuation = completion

        switch locationManager.authorizationStatus {
        case .authorizedWhenInUse, .authorizedAlways:
            locationManager.requestLocation()
        case .notDetermined:
            locationManager.requestWhenInUseAuthorization()
            // Resumes in locationManagerDidChangeAuthorization once the
            // user responds to the system prompt.
        case .denied, .restricted:
            completion(.failure(NavigationError.locationUnavailable))
            locationContinuation = nil
        @unknown default:
            completion(.failure(NavigationError.locationUnavailable))
            locationContinuation = nil
        }
    }

    private func resolveAndRoute(
        to destination: String,
        from location: CLLocation,
        completion: @escaping (Result<Void, Error>) -> Void
    ) {
        let searchRequest = MKLocalSearch.Request()
        searchRequest.naturalLanguageQuery = destination
        searchRequest.region = MKCoordinateRegion(
            center: location.coordinate,
            latitudinalMeters: 5000,
            longitudinalMeters: 5000
        )

        MKLocalSearch(request: searchRequest).start { [weak self] response, error in
            guard let self, self.isNavigating else { return }
            guard let mapItem = response?.mapItems.first else {
                completion(.failure(error ?? NavigationError.destinationNotFound))
                return
            }
            self.route(to: mapItem, from: location, completion: completion)
        }
    }

    private func route(
        to destination: MKMapItem,
        from location: CLLocation,
        completion: @escaping (Result<Void, Error>) -> Void
    ) {
        let directionsRequest = MKDirections.Request()
        directionsRequest.source = MKMapItem(placemark: MKPlacemark(coordinate: location.coordinate))
        directionsRequest.destination = destination
        directionsRequest.transportType = .walking

        MKDirections(request: directionsRequest).calculate { [weak self] response, error in
            guard let self, self.isNavigating else { return }
            guard let route = response?.routes.first else {
                completion(.failure(error ?? NavigationError.routeNotFound))
                return
            }
            completion(.success(()))
            self.speakRoute(route, destination: destination)
        }
    }

    private func speakRoute(_ route: MKRoute, destination: MKMapItem) {
        let instructions = route.steps
            .map(\.instructions)
            .filter { !$0.isEmpty }
        guard !instructions.isEmpty else {
            voiceOutput.speak("I found a route, but no step-by-step instructions were available.")
            return
        }

        let destinationName = destination.name ?? "your destination"
        let travelMinutes = max(1, Int(ceil(route.expectedTravelTime / 60)))
        let arrivalDate = Date().addingTimeInterval(route.expectedTravelTime)
        let arrivalFormatter = DateFormatter()
        arrivalFormatter.locale = .current
        arrivalFormatter.timeStyle = .short
        arrivalFormatter.dateStyle = .none

        let distance: String
        if route.distance < 1_000 {
            let meters = Int((route.distance / 10).rounded() * 10)
            distance = "\(max(10, meters)) meters"
        } else {
            let miles = route.distance / 1_609.344
            distance = String(format: "%.1f miles", miles)
        }

        let numberedSteps = instructions.enumerated().map { index, instruction in
            index == 0
                ? "First, \(instruction)"
                : "Then, \(instruction)"
        }
        let advisories = route.advisoryNotices.isEmpty
            ? ""
            : " Route notice: \(route.advisoryNotices.joined(separator: ". "))."
        let summary = """
        Walking directions to \(destinationName). \
        The route is \(distance) and should take about \(travelMinutes) minutes. \
        Your estimated arrival time is \(arrivalFormatter.string(from: arrivalDate)).\(advisories) \
        \(numberedSteps.joined(separator: ". "))
        """
        voiceOutput.speak(summary)
    }
}

extension MapNavigator: CLLocationManagerDelegate {
    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        guard let continuation = locationContinuation else { return }
        switch manager.authorizationStatus {
        case .authorizedWhenInUse, .authorizedAlways:
            manager.requestLocation()
        case .denied, .restricted:
            continuation(.failure(NavigationError.locationUnavailable))
            locationContinuation = nil
        case .notDetermined:
            break
        @unknown default:
            continuation(.failure(NavigationError.locationUnavailable))
            locationContinuation = nil
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last else { return }
        locationContinuation?(.success(location))
        locationContinuation = nil
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        locationContinuation?(.failure(error))
        locationContinuation = nil
    }
}

enum NavigationError: LocalizedError {
    case locationUnavailable
    case destinationNotFound
    case routeNotFound

    var errorDescription: String? {
        switch self {
        case .locationUnavailable: return "Location access isn't available."
        case .destinationNotFound: return "Couldn't find that destination."
        case .routeNotFound: return "Couldn't find a walking route."
        }
    }
}

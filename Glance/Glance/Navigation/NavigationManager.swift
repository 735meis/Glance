//
//  NavigationManager.swift
//  Glance
//

import Combine
import CoreLocation
import Foundation
@preconcurrency import MapKit

/// GPS navigation backed exclusively by Apple Maps and Core Location.
///
/// This type never receives a camera frame and never calls the vision model.
@MainActor
final class NavigationManager: NSObject, ObservableObject {
    enum State: Equatable {
        case idle
        case locating
        case searching
        case routing
        case navigating
        case arrived
        case failed(String)

        var isLoading: Bool {
            switch self {
            case .locating, .searching, .routing:
                true
            case .idle, .navigating, .arrived, .failed:
                false
            }
        }
    }

    @Published private(set) var activeRoute: MKRoute?
    @Published private(set) var destinationCoordinate: CLLocationCoordinate2D?
    @Published private(set) var destinationName = "Destination"
    @Published private(set) var expectedTravelMinutes: Int?
    @Published private(set) var remainingTravelMinutes: Int?
    @Published private(set) var totalDistance: CLLocationDistance?
    @Published private(set) var remainingDistance: CLLocationDistance?
    @Published private(set) var currentStepDistance: CLLocationDistance?
    @Published private(set) var currentStep = "Waiting for a destination."
    @Published private(set) var spokenSummary = "Say a destination to begin navigation."
    @Published private(set) var state: State = .idle

    /// Compatibility for callers created before `activeRoute` was introduced.
    var route: MKRoute? { activeRoute }

    private let locationManager = CLLocationManager()
    private let voiceOutput: any VoiceOutputProviding

    private var pendingDestination: String?
    private var search: MKLocalSearch?
    private var directions: MKDirections?
    private var completion: ((Result<Void, Error>) -> Void)?
    private var navigableStepIndices: [Int] = []
    private var currentNavigableStep = 0
    private var routeStartedAt: Date?

    override convenience init() {
        self.init(voiceOutput: SpeechOutput())
    }

    init(voiceOutput: any VoiceOutputProviding) {
        self.voiceOutput = voiceOutput
        super.init()

        locationManager.delegate = self
        locationManager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        locationManager.activityType = .fitness
        locationManager.distanceFilter = 8
        locationManager.pausesLocationUpdatesAutomatically = false
    }

    func startNavigation(to destinationQuery: String) {
        calculateRoute(to: destinationQuery)
    }

    func calculateRoute(to destination: String) {
        let trimmedDestination = destination
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedDestination.isEmpty else {
            fail(with: NavigationManagerError.emptyDestination)
            return
        }

        resetRoute(keepingVoiceActive: true)
        pendingDestination = trimmedDestination
        destinationName = trimmedDestination
        currentStep = "Finding your current location."
        spokenSummary = "Finding directions to \(trimmedDestination)."
        state = .locating

        switch locationManager.authorizationStatus {
        case .authorizedAlways, .authorizedWhenInUse:
            locationManager.requestLocation()
        case .notDetermined:
            locationManager.requestWhenInUseAuthorization()
        case .denied, .restricted:
            fail(with: NavigationManagerError.locationPermissionDenied)
        @unknown default:
            fail(with: NavigationManagerError.locationUnavailable)
        }
    }

    func stopNavigation() {
        resetRoute(keepingVoiceActive: false)
        completion = nil
        pendingDestination = nil
        state = .idle
        currentStep = "Navigation stopped."
    }

    private func searchForDestination(
        _ destination: String,
        from location: CLLocation
    ) {
        state = .searching
        currentStep = "Searching Apple Maps for \(destination)."

        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = destination
        request.resultTypes = [.address, .pointOfInterest]
        request.region = MKCoordinateRegion(
            center: location.coordinate,
            latitudinalMeters: 40_000,
            longitudinalMeters: 40_000
        )

        let search = MKLocalSearch(request: request)
        self.search = search
        search.start { [weak self] response, error in
            Task { @MainActor [weak self] in
                guard let self, self.search === search else { return }
                self.search = nil

                guard let response, !response.mapItems.isEmpty else {
                    self.fail(
                        with: error ?? NavigationManagerError.destinationNotFound
                    )
                    return
                }

                guard let nearestDestination = response.mapItems.min(
                    by: {
                        self.distance(from: location, to: $0)
                            < self.distance(from: location, to: $1)
                    }
                ) else {
                    self.fail(with: NavigationManagerError.destinationNotFound)
                    return
                }

                self.calculateDirections(to: nearestDestination)
            }
        }
    }

    private func calculateDirections(to destination: MKMapItem) {
        state = .routing
        destinationName = destination.name ?? pendingDestination ?? "Destination"
        destinationCoordinate = destination.placemark.coordinate
        currentStep = "Calculating the walking route."

        let request = MKDirections.Request()
        request.source = MKMapItem.forCurrentLocation()
        request.destination = destination
        request.transportType = .walking
        request.requestsAlternateRoutes = false

        let directions = MKDirections(request: request)
        self.directions = directions
        directions.calculate { [weak self] response, error in
            Task { @MainActor [weak self] in
                guard let self, self.directions === directions else { return }
                self.directions = nil

                guard let route = response?.routes.first else {
                    self.fail(
                        with: error ?? NavigationManagerError.routeNotFound
                    )
                    return
                }

                self.publish(route: route, destination: destination)
            }
        }
    }

    private func publish(route: MKRoute, destination: MKMapItem) {
        let minutes = max(1, Int(ceil(route.expectedTravelTime / 60)))
        let stepIndices = route.steps.indices.filter {
            !route.steps[$0].instructions
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .isEmpty
        }

        activeRoute = route
        destinationCoordinate = destination.placemark.coordinate
        destinationName = destination.name ?? pendingDestination ?? "Destination"
        expectedTravelMinutes = minutes
        remainingTravelMinutes = minutes
        totalDistance = route.distance
        remainingDistance = route.distance
        navigableStepIndices = stepIndices
        currentNavigableStep = 0
        routeStartedAt = Date()
        state = .navigating

        let firstInstruction: String
        if let firstIndex = stepIndices.first {
            let step = route.steps[firstIndex]
            firstInstruction = step.instructions
            currentStepDistance = step.distance
        } else {
            firstInstruction = "Proceed along the highlighted route."
            currentStepDistance = nil
        }
        currentStep = firstInstruction

        let firstDirection = currentStepDistance.map {
            "In \(formattedDistance($0)), \(firstInstruction)."
        } ?? firstInstruction
        let summary = """
        Starting walking directions to \(destinationName). \
        Distance is \(formattedDistance(route.distance)), \
        estimated time \(minutes) \(minutes == 1 ? "minute" : "minutes"). \
        \(firstDirection)
        """

        spokenSummary = summary
        voiceOutput.speak(summary)
        locationManager.startUpdatingLocation()
        completion?(.success(()))
        completion = nil
    }

    private func updateProgress(using location: CLLocation) {
        guard
            state == .navigating,
            let route = activeRoute,
            let destinationCoordinate
        else { return }

        let destinationLocation = CLLocation(
            latitude: destinationCoordinate.latitude,
            longitude: destinationCoordinate.longitude
        )
        if location.distance(from: destinationLocation) <= 20 {
            arrive()
            return
        }

        guard
            currentNavigableStep < navigableStepIndices.count
        else {
            updateRemainingMetrics(
                distance: location.distance(from: destinationLocation),
                route: route
            )
            return
        }

        let routeStepIndex = navigableStepIndices[currentNavigableStep]
        let step = route.steps[routeStepIndex]
        guard let boundary = finalCoordinate(of: step.polyline) else { return }

        let distanceToManeuver = location.distance(
            from: CLLocation(
                latitude: boundary.latitude,
                longitude: boundary.longitude
            )
        )
        currentStepDistance = distanceToManeuver

        let laterDistance = navigableStepIndices
            .dropFirst(currentNavigableStep + 1)
            .reduce(0.0) { $0 + route.steps[$1].distance }
        updateRemainingMetrics(
            distance: distanceToManeuver + laterDistance,
            route: route
        )

        // Let the starting summary finish before announcing the first
        // automatic maneuver update.
        guard Date().timeIntervalSince(routeStartedAt ?? .distantPast) >= 3 else {
            return
        }

        let approachThreshold = max(12, min(35, step.distance * 0.2))
        guard distanceToManeuver <= approachThreshold else { return }
        advanceToNextStep(on: route)
    }

    private func advanceToNextStep(on route: MKRoute) {
        currentNavigableStep += 1

        guard currentNavigableStep < navigableStepIndices.count else {
            currentStep = "Continue to \(destinationName)."
            spokenSummary = currentStep
            voiceOutput.speak(currentStep)
            return
        }

        let step = route.steps[navigableStepIndices[currentNavigableStep]]
        currentStep = step.instructions
        currentStepDistance = step.distance

        let announcement = step.distance > 0
            ? "In \(formattedDistance(step.distance)), \(step.instructions)."
            : step.instructions
        spokenSummary = announcement
        voiceOutput.speak(announcement)
    }

    private func updateRemainingMetrics(
        distance: CLLocationDistance,
        route: MKRoute
    ) {
        remainingDistance = max(0, distance)
        guard route.distance > 0 else { return }

        let remainingSeconds = route.expectedTravelTime
            * min(1, max(0, distance / route.distance))
        remainingTravelMinutes = max(1, Int(ceil(remainingSeconds / 60)))
    }

    private func arrive() {
        locationManager.stopUpdatingLocation()
        remainingDistance = 0
        remainingTravelMinutes = 0
        currentStepDistance = 0
        currentStep = "You have arrived at \(destinationName)."
        spokenSummary = currentStep
        state = .arrived
        voiceOutput.speak(currentStep)
    }

    private func finalCoordinate(
        of polyline: MKPolyline
    ) -> CLLocationCoordinate2D? {
        guard polyline.pointCount > 0 else { return nil }
        return polyline.points()[polyline.pointCount - 1].coordinate
    }

    private func distance(
        from origin: CLLocation,
        to mapItem: MKMapItem
    ) -> CLLocationDistance {
        mapItem.placemark.location?.distance(from: origin)
            ?? .greatestFiniteMagnitude
    }

    func formattedDistance(_ distance: CLLocationDistance) -> String {
        if distance < 1_000 {
            let feet = max(10, Int((distance * 3.28084 / 10).rounded() * 10))
            return "\(feet) feet"
        }
        return String(format: "%.1f miles", distance / 1_609.344)
    }

    private func resetRoute(keepingVoiceActive: Bool) {
        search?.cancel()
        directions?.cancel()
        search = nil
        directions = nil
        locationManager.stopUpdatingLocation()
        activeRoute = nil
        destinationCoordinate = nil
        expectedTravelMinutes = nil
        remainingTravelMinutes = nil
        totalDistance = nil
        remainingDistance = nil
        currentStepDistance = nil
        navigableStepIndices = []
        currentNavigableStep = 0
        routeStartedAt = nil
        if !keepingVoiceActive {
            voiceOutput.stop()
        }
    }

    private func fail(with error: Error) {
        resetRoute(keepingVoiceActive: true)
        let message = (error as? LocalizedError)?.errorDescription
            ?? error.localizedDescription
        state = .failed(message)
        currentStep = message
        spokenSummary = message
        voiceOutput.speak(message)
        completion?(.failure(error))
        completion = nil
    }
}

extension NavigationManager: CLLocationManagerDelegate {
    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        guard pendingDestination != nil else { return }

        switch manager.authorizationStatus {
        case .authorizedAlways, .authorizedWhenInUse:
            manager.requestLocation()
        case .denied, .restricted:
            fail(with: NavigationManagerError.locationPermissionDenied)
        case .notDetermined:
            break
        @unknown default:
            fail(with: NavigationManagerError.locationUnavailable)
        }
    }

    func locationManager(
        _ manager: CLLocationManager,
        didUpdateLocations locations: [CLLocation]
    ) {
        guard let location = locations.last else { return }

        if state == .locating {
            guard let destination = pendingDestination else { return }
            searchForDestination(destination, from: location)
        } else if state == .navigating {
            updateProgress(using: location)
        }
    }

    func locationManager(
        _ manager: CLLocationManager,
        didFailWithError error: Error
    ) {
        if state == .locating {
            fail(with: error)
        }
    }
}

extension NavigationManager: MapNavigating {
    func startNavigation(
        to destination: String,
        completion: @escaping (Result<Void, Error>) -> Void
    ) {
        self.completion = completion
        startNavigation(to: destination)
    }
}

private enum NavigationManagerError: LocalizedError {
    case emptyDestination
    case locationPermissionDenied
    case locationUnavailable
    case destinationNotFound
    case routeNotFound

    var errorDescription: String? {
        switch self {
        case .emptyDestination:
            "Please say where you would like to go."
        case .locationPermissionDenied:
            "Location access is off. Enable location access for Glance in Settings."
        case .locationUnavailable:
            "Your current location is unavailable. Please try again."
        case .destinationNotFound:
            "I couldn't find that destination in Apple Maps."
        case .routeNotFound:
            "I couldn't calculate a walking route to that destination."
        }
    }
}

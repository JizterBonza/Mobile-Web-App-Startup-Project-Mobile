# mobile_app

AgrifyConnect (`agriconnect`) is a multi-role agriculture marketplace Flutter app.

**Preparing a technical review?** Use the [Code review guide](docs/CODE_REVIEW_GUIDE.md) for a timed walkthrough, important code by module, review checks, and a findings template.

**Working on authentication?** Read the [Login and signup codebase guide](docs/AUTH_LOGIN_SIGNUP_GUIDE.md) for the UI structure, API flow, session storage, role navigation, and important functions.

**New to this codebase or to Flutter?** Start with [docs/CODEBASE_OVERVIEW.md](docs/CODEBASE_OVERVIEW.md) — a high-level tour of folders, how data flows, and where to read first.

## Nearby Agrivet stores

The customer dashboard sends the selected delivery address's saved latitude and
longitude as `lat` and `long` to `GET /api/shops/nearby`. It sends
`radius_km=25` from `AppConfig.nearbyAgrivetRadiusKm`. The 25 km radius is pending
product review. The carousel preserves the API's straight-line distance order
and default limit of 20 zone-eligible stores.

The `/api/search` and `/api/featured` endpoints apply delivery-zone coverage
without a radius cap. The dashboard displays their results independently of
the nearby carousel.

## Getting Started

This project is a starting point for a Flutter application.

A few resources to get you started if this is your first Flutter project:

- [Lab: Write your first Flutter app](https://docs.flutter.dev/get-started/codelab)
- [Cookbook: Useful Flutter samples](https://docs.flutter.dev/cookbook)

For help getting started with Flutter development, view the
[online documentation](https://docs.flutter.dev/), which offers tutorials,
samples, guidance on mobile development, and a full API reference.

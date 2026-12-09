# Trackingplan iOS SDK

With Trackingplan for iOS you can make sure that your tracking is going as you planned without changing your current analytics stack or code.

Trackingplan will monitor traffic between your app and data destinations and automatically detect any changes in your analytics implementation and warn you about inconsistencies like hit drops, missing properties, rogue events, and more.

<img src="https://user-images.githubusercontent.com/47759/125635223-8298353f-168f-4e31-a881-bc1cb7b21b7e.png" width="400" />

Trackingplan is currently available for Web, iOS and Android. More clients will come soon.

To get your Trackingplan ID, [sign up](https://app.trackingplan.com/signup) and create a tracking plan for your app. The iOS tab of the plan's install step shows its Trackingplan ID; use it in place of `YOUR_TP_ID` in the examples below.


## Requirements

iOS 14.0 or later.

## Install the SDK

The recommended way to install Trackingplan for iOS is using Swift Package Manager because it makes it simple to install and upgrade.

First, add the Trackingplan dependency using Xcode, like so:

In Xcode, go to File -> Add Package Dependencies...

<img src="https://user-images.githubusercontent.com/47759/125598926-ab3b6af9-cf09-4fac-97f8-b3242c9acf21.png" width="300" />

If you are asked to choose the project, please choose the one you want to add Trackingplan to.

<img src="https://user-images.githubusercontent.com/47759/125629839-f7090646-503e-4cf8-b669-5bfe0f442937.png" width="300" />

In the search box please put ```https://github.com/trackingplan/trackingplan-ios``` and click next.

<img src="https://user-images.githubusercontent.com/47759/125630384-b4544f77-202f-4567-87bb-c3582535099e.png" width="300" />

Choose the `Version` and leave the default selection for the latest version or customize if needed.

<img src="https://user-images.githubusercontent.com/47759/125630747-06b6df35-4cf0-4312-921e-5ddcdf054d0c.png" width="300" />

Click finish and you will see the library added to the Swift Package Dependencies section.

<img src="https://user-images.githubusercontent.com/47759/125632336-631f195c-4fbb-462a-8255-5e2c67f3f6e7.png" width="300" />
<img src="https://user-images.githubusercontent.com/47759/125632486-18754bb0-8476-4784-a06e-e66b83b7217f.png" width="300" />

Then in your application delegate’s -  `application(_:didFinishLaunchingWithOptions:)` method, set up the SDK like so:

```swift
// AppDelegate.swift
func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
    // Override point for customization after application launch.

    // Initialize Trackingplan SDK
    Trackingplan.initialize(tpId: "YOUR_TP_ID")

    return true
}
```

And of course, import the SDK:

```swift
// AppDelegate.swift
import Trackingplan
```

All set!

## Configuration options

`Trackingplan.initialize` takes these optional parameters besides `tpId`:

| Parameter | Description | Default |
| --- | --- | --- |
| `environment` | Isolates the data of production from other environments, e.g. `"DEV"`. | `"PRODUCTION"` |
| `tags` | Key-value strings attached to the data sent to Trackingplan. See [Using tags](#using-tags). | `[:]` |
| `sourceAlias` | Differentiates between sources, e.g. `"ios_app"`. | `"ios"` |
| `customDomains` | Extends the list of monitored domains. Maps the domain to look for to the alias you want for that analytics destination, e.g. `["mixpanel.com": "Mixpanel"]`. | `[:]` |
| `debug` | Shows Trackingplan debugging information in the console. | `false` |
| `dryRun` | Does not send any data to Trackingplan. Requires `debug: true`; otherwise the SDK does not start. | `false` |
| `trackingplanEndpoint` | For internal use only; please let us know if you need to change it. | |

### Example
```swift
Trackingplan.initialize(
    tpId: "YOUR_TP_ID",
    environment: "DEV",
    sourceAlias: "my_ios_app",
    customDomains: ["my.domain.com": "myanalytics"],
    debug: true
)
```

## Using tags
Tags are a pair of key-value strings that will be used for tagging data sent to Trackingplan. They can be used from your Trackingplan dashboard for debugging purposes, for example, to filter warnings affecting a specific app version, country and so on.

### Example
```swift
// Initialize Trackingplan SDK
Trackingplan.initialize(
    tpId: "YOUR_TP_ID",
    tags: [
        // "app_version": "1.0.0", Omitted, this is automatically set
        "lang": "en",
        "country": "us"
    ]
)
```

### Updating tags after initialization
You can update tags dynamically after the SDK has been initialized. This is useful for adding or updating contextual information as your app state changes.

```swift
// Update tags at any point after initialization
Trackingplan.updateTags([
    "user_type": "premium",
    "experiment_variant": "B",
    "country": "uk"  // This will override the previous "us" value
])
```

The `updateTags` method:
- Merges new tags with existing ones
- Overwrites values for existing keys
- Can be called from any thread (thread-safe)
- Takes effect immediately for all subsequent tracked events

## Can I install SDK using Cocoapods?

Yes, we also support installation using CocoaPods.

First, add the Trackingplan dependency to your Podfile, like so:

```ruby
pod 'Trackingplan', :git => 'https://github.com/trackingplan/trackingplan-ios.git', :tag => '2.2.0'
```

Then in your application delegate’s - `application(_:didFinishLaunchingWithOptions:)` method, set up the SDK like so:

```swift
// AppDelegate.swift
func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
    // Override point for customization after application launch.

    // Initialize Trackingplan SDK
    Trackingplan.initialize(tpId: "YOUR_TP_ID")

    return true
}
```

And of course, import the SDK:

```swift
// AppDelegate.swift
import Trackingplan
```

All set!

## Need help?
Questions? Problems? Need more info? We can help! Contact us [here](mailto:team@trackingplan.com).


## Learn more
Visit www.trackingplan.com


## License
Copyright © 2021 Trackingplan Inc. All Rights Reserved.

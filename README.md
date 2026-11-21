Boot iOS under iPhone virtualization.

We boot into a modified Apple iOS restore environment that has an root shell running Apple OSS Bash.

The iPhones depicted in the table below are supported. Other versions work, but we only provide fully tested support for these versions.

| iPhone Model              | Identifier | Board Config | Board ID | iOS Version  | Build ID |
| ---                       | ---        | ---          | ---      | ---          | ---      |
| iPhone X (Global)         | iPhone10,3 | D22AP        | 0x06     | 11.1         | 15B93    |
| iPhone X (GSM)            | iPhone10,6 | D221AP       | 0x0E     | 11.1         | 15B93    |
| iPhone XS                 | iPhone11,2 | D321AP       | 0x0E     | 12.0         | 16A366   |
| iPhone XS Max (China)     | iPhone11,4 | D331AP       | 0x0A     | 12.0         | 16A366   |
| iPhone XS Max             | iPhone11,6 | D331pAP      | 0x1A     | 12.0         | 16A366   |
| iPhone 11                 | iPhone12,1 | N104AP       | 0x04     | 13.0         | 17A577   |
| iPhone 11 Pro             | iPhone12,3 | D421AP       | 0x06     | 13.0         | 17A577   |
| iPhone 11 Pro Max         | iPhone12,5 | D431AP       | 0x02     | 13.0         | 17A577   |
| iPhone 12 mini            | iPhone13,1 | D52gAP       | 0x0A     | 14.1         | 18A8395  |
| iPhone 12                 | iPhone13,2 | D53gAP       | 0x0C     | 14.1         | 18A8395  |
| iPhone 12 Pro             | iPhone13,3 | D53pAP       | 0x0E     | 14.1         | 18A8395  |
| iPhone 12 Pro Max         | iPhone13,4 | D54pAP       | 0x08     | 14.1         | 18A8395  |
| iPhone 13 mini            | iPhone14,4 | D16AP        | 0x08     | 15.0         | 19A346   |
| iPhone 13                 | iPhone14,5 | D17AP        | 0x0A     | 15.0         | 19A346   |
| iPhone 13 Pro             | iPhone14,2 | D63AP        | 0x0C     | 15.0         | 19A346   |
| iPhone 13 Pro Max         | iPhone14,3 | D64AP        | 0x0E     | 15.0         | 19A346   |
| iPhone 14                 | iPhone14,7 | D27AP        | 0x18     | 16.0         | 20A362   |
| iPhone 14 Plus            | iPhone14,8 | D28AP        | 0x1A     | 16.0         | 20A362   |
| iPhone 14 Pro             | iPhone15,2 | D73AP        | 0x0C     | 16.0         | 20A362   |
| iPhone 14 Pro Max         | iPhone15,3 | D74AP        | 0x0E     | 16.0         | 20A362   |
| iPhone 15                 | iPhone15,4 | D37AP        | 0x08     | 17.0.2       | 21A350   |
| iPhone 15 Plus            | iPhone15,5 | D38AP        | 0x0A     | 17.0.2       | 21A350   |
| iPhone 15 Pro             | iPhone16,1 | D83AP        | 0x04     | 17.0.2       | 21A350   |
| iPhone 15 Pro Max         | iPhone16,2 | D84AP        | 0x06     | 17.0.2       | 21A350   |
| iPhone 16                 | iPhone17,3 | D47AP        | 0x08     | 18.0         | 22A3354  |
| iPhone 16 Plus            | iPhone17,4 | D48AP        | 0x0A     | 18.0         | 22A3354  |
| iPhone 16 Pro             | iPhone17,1 | D93AP        | 0x0C     | 18.0         | 22A3354  |
| iPhone 16 Pro Max         | iPhone17,2 | D94AP        | 0x0E     | 18.0         | 22A3354  |
| iPhone Air                | iPhone18,4 | D23AP        | 0x08     | 26.0         | 23A341   |
| iPhone 17                 | iPhone18,3 | V57AP        | 0x0A     | 26.0         | 23A341   |
| iPhone 17 Pro             | iPhone18,1 | V53AP        | 0x0C     | 26.0         | 23A341   |
| iPhone 17 Pro Max         | iPhone18,2 | V54AP        | 0x0E     | 26.0         | 23A341   |
| iPhone 18 Pro             | iPhone19,2 | V63AP        | 0x0A     | 27.0         | 24A437   |
| iPhone 18 Pro Max (US)    | iPhone19,3 | V64AP        | 0x0C     | 27.0         | 24A437   |
| iPhone 18 Pro Max         | iPhone19,7 | V64sAP       | 0x12     | 27.0         | 24A437   |

### Build

Obtain the iOS 11.2 SDK: iPhoneOS11.2.sdk. Either extract it from Xcode 9.2 or download it from the link below which also provides symbols for private frameworks:
```Bash
$ curl -fLO https://github.com/xybp888/iOS-SDKs/releases/download/iOS-SDKs/iPhoneOS11.2.sdk.zip && unzip iPhoneOS11.2.sdk.zip -d sdk/ # Its content must be unzipped to sdk/
```

Compile iOS system components and internals:
```Bash
$ make-ios.sh
```

Compile the iPhone emulator:
```Bash
$ config.sh # Only run once.
$ build.sh
```

### Setup

```Bash
$ setup.sh <iPhone ID> <iOS version> <IPSW file>
```

### Boot

```Bash
$ boot.sh <iPhone ID> <iOS version> <firmware/DeviceID__BuildID>
```

### Example

Assume that we wish to boot iOS 18 on an emulated iPhone 16.

```Bash
$ setup.sh iPhone17,3 18.0 iPhone17,3_18.0_22A3354_Restore.ipsw
$ boot.sh iPhone17,3 18.0 firmware/22A3354__iPhone17,3/
```

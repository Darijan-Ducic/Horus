# Horus brand

The product name is Horus. App name, menus, permissions, executable, Swift module and newly saved MP4 prefixes use Horus. The existing app.webcam.studio bundle identifier remains stable for continuity; internal source/test folder names are implementation details.

The user-provided Horus drawing is a sketch reference for a new minimal black-on-white mark. The generated mark keeps the brow, hollow almond contour, tear and lower curl, with no central iris or pupil. The standalone source PNG is1024×1024 grayscale on opaque white. The macOS icon uses the same mark on a white rounded tile with transparent outsidecorners. Source assets and generation prompt are in Resources/Brand.

The app interface is monochrome: white background, black controls and text, grayscale secondary states. This is a UI/brand palette, not a camera video filter. No additional recording options are introduced.

The reference font was verified in the user's sibling project ~/Documents/ChatGPT/Baijiu Machine/Sources/BaijiuApp.swift: SwiftUI system San Francisco,14pt semibold headings and12pt regular body/status. Horus uses the same family and size/weight pattern. No custom font files or installation are necessary.

Build output is build/Horus.app. The header logo is bundled as HorusLogo.png, and AppIcon.icns is generated from the same source at build time. Verify name/module references, recording filename prefix, monochrome assets, icon sizes, build/signature, existing media tests and native app UI. Do not open camera/screen hardware for the branding check; close the test app afterward.

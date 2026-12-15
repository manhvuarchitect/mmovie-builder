#!/usr/bin/env python3
"""Configure generated Android (Mobile + TV flavors) and iOS projects for m.Movie."""

from __future__ import annotations

import json
import os
import plistlib
import re
from pathlib import Path
from statistics import median

from PIL import Image, ImageDraw


ROOT = Path(__file__).resolve().parent.parent
APP_PACKAGE = "com.manhvuarchitect.mmovie"
TV_APP_PACKAGE = "com.manhvuarchitect.mmovie.tv"
METHOD_CHANNEL = "com.manhvuarchitect.mmovie/device"
ICON2_SOURCE = ROOT / "assets" / "mMovie_Icon2.png"
ICON_FG_SOURCE = ROOT / "assets" / "mMovie_Icon_nobackground.png"


def _sample_corner_color(im: Image.Image) -> tuple[int, int, int]:
    """Sample median RGB background color from the four corners of Icon2."""
    rgb = im.convert("RGB")
    w, h = rgb.size
    samples: list[tuple[int, int, int]] = []
    for ox in (4, 16, 32):
        for oy in (4, 16, 32):
            if ox < w and oy < h:
                samples.extend([
                    rgb.getpixel((ox, oy)),
                    rgb.getpixel((w - 1 - ox, oy)),
                    rgb.getpixel((ox, h - 1 - oy)),
                    rgb.getpixel((w - 1 - ox, h - 1 - oy)),
                ])
    if not samples:
        return (253, 253, 252)
    return (
        int(median(p[0] for p in samples)),
        int(median(p[1] for p in samples)),
        int(median(p[2] for p in samples)),
    )


def _load_icon_sources() -> tuple[Image.Image, Image.Image, tuple[int, int, int]]:
    """Load Icon2 (RGB), trimmed transparent foreground logo (RGBA), and corner bg_rgb."""
    if not ICON2_SOURCE.exists():
        raise FileNotFoundError(f"Icon2 source not found: {ICON2_SOURCE}")
    if not ICON_FG_SOURCE.exists():
        raise FileNotFoundError(f"Transparent logo source not found: {ICON_FG_SOURCE}")

    icon2 = Image.open(ICON2_SOURCE).convert("RGB")
    bg_rgb = _sample_corner_color(icon2)

    fg_raw = Image.open(ICON_FG_SOURCE)
    if "A" not in fg_raw.getbands():
        raise ValueError(f"{ICON_FG_SOURCE} does not contain an alpha channel.")
    fg_rgba = fg_raw.convert("RGBA")
    alpha = fg_rgba.getchannel("A")
    bbox = alpha.point(lambda a: 255 if a > 8 else 0).getbbox()
    logo_tight = fg_rgba.crop(bbox) if bbox else fg_rgba

    return icon2, logo_tight, bg_rgb


def _make_round_icon(icon_rgb: Image.Image, size: int) -> Image.Image:
    resized = icon_rgb.resize((size, size), Image.Resampling.LANCZOS).convert("RGBA")
    circle_mask = Image.new("L", (size, size), 0)
    draw = ImageDraw.Draw(circle_mask)
    draw.ellipse((0, 0, size - 1, size - 1), fill=255)
    out = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    out.paste(resized, (0, 0), circle_mask)
    return out


def _make_adaptive_foreground(logo_tight: Image.Image, size: int) -> Image.Image:
    """Scale transparent logo so width/height fit <= 60% of the 108dp adaptive canvas."""
    canvas = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    max_dim = int(round(size * 0.60))
    lw, lh = logo_tight.size
    scale = min(max_dim / lw, max_dim / lh)
    nw = max(1, int(round(lw * scale)))
    nh = max(1, int(round(lh * scale)))
    resized = logo_tight.resize((nw, nh), Image.Resampling.LANCZOS)
    canvas.paste(resized, ((size - nw) // 2, (size - nh) // 2), resized)
    return canvas


def _make_tv_banner(logo_tight: Image.Image, bg_rgb: tuple[int, int, int]) -> Image.Image:
    """Create 320x180 Android TV Leanback banner using sampled background and centered logo."""
    w, h = 320, 180
    banner = Image.new("RGB", (w, h), bg_rgb)
    lw, lh = logo_tight.size
    scale = min((w * 0.72) / lw, (h * 0.68) / lh)
    nw = max(1, int(round(lw * scale)))
    nh = max(1, int(round(lh * scale)))
    resized = logo_tight.resize((nw, nh), Image.Resampling.LANCZOS)
    banner.paste(resized, ((w - nw) // 2, (h - nh) // 2), resized)
    return banner


def _ensure_gradle_block(text: str, block_name: str, entries: list[tuple[str, str]]) -> str:
    """Idempotently ensure a Gradle block (e.g. buildFeatures, lint) contains all key=line entries."""
    match = re.search(rf"(^[ \t]*{re.escape(block_name)}\s*\{{)", text, flags=re.M)
    if match:
        start = match.end()
        depth = 1
        pos = start
        while pos < len(text) and depth > 0:
            ch = text[pos]
            if ch == "{":
                depth += 1
            elif ch == "}":
                depth -= 1
            pos += 1
        block_body = text[start : pos - 1]
        missing = [line for key, line in entries if not re.search(rf"\b{re.escape(key)}\b", block_body)]
        if not missing:
            return text
        insert_text = "\n" + "\n".join(f"        {line}" for line in missing)
        if not block_body.startswith("\n"):
            insert_text += "\n"
        return text[:start] + insert_text + text[start:]

    block_lines = "\n".join(f"        {line}" for _, line in entries)
    new_block = f"\n    {block_name} {{\n{block_lines}\n    }}\n"
    if "    buildTypes {" in text:
        return text.replace("    buildTypes {", new_block + "\n    buildTypes {", 1)
    return re.sub(r"\n\}\s*$", "\n" + new_block + "\n}\n", text, count=1)


def _has_release_signing_env() -> bool:
    return all(
        bool(os.environ.get(k, "").strip())
        for k in (
            "ANDROID_KEYSTORE_PATH",
            "ANDROID_KEYSTORE_PASSWORD",
            "ANDROID_KEY_ALIAS",
            "ANDROID_KEY_PASSWORD",
        )
    )


def _configure_kts_release_signing(text: str) -> str:
    """Idempotently add signingConfigs.release and point buildTypes.release to it."""
    release_config_block = '''        create("release") {
            val keystorePath = System.getenv("ANDROID_KEYSTORE_PATH")
                ?: error("ANDROID_KEYSTORE_PATH is required for release signing")
            storeFile = file(keystorePath)
            storePassword = System.getenv("ANDROID_KEYSTORE_PASSWORD")
                ?: error("ANDROID_KEYSTORE_PASSWORD is required for release signing")
            keyAlias = System.getenv("ANDROID_KEY_ALIAS")
                ?: error("ANDROID_KEY_ALIAS is required for release signing")
            keyPassword = System.getenv("ANDROID_KEY_PASSWORD")
                ?: error("ANDROID_KEY_PASSWORD is required for release signing")
        }'''

    if 'create("release")' not in text:
        signing_match = re.search(r"(^[ \t]*signingConfigs\s*\{\s*\n)", text, flags=re.M)
        if signing_match:
            pos = signing_match.end()
            text = text[:pos] + release_config_block + "\n" + text[pos:]
        else:
            signing_block = f"\n    signingConfigs {{\n{release_config_block}\n    }}\n"
            if "    buildTypes {" in text:
                text = text.replace("    buildTypes {", signing_block + "\n    buildTypes {", 1)
            else:
                text = re.sub(r"\n\}\s*$", "\n" + signing_block + "\n}\n", text, count=1)

    text = text.replace(
        'signingConfig = signingConfigs.getByName("debug")',
        'signingConfig = signingConfigs.getByName("release")',
    )
    if 'signingConfigs.getByName("release")' not in text:
        text = re.sub(
            r"(^[ \t]*(?:getByName\(\"release\"\)|release)\s*\{\s*\n)",
            r'\1            signingConfig = signingConfigs.getByName("release")\n',
            text,
            count=1,
            flags=re.M,
        )
    return text


def configure_android(
    icon2_rgb: Image.Image,
    logo_tight: Image.Image,
    bg_rgb: tuple[int, int, int],
    generated_icons: list[str],
) -> None:
    android_dir = ROOT / "android"
    if not android_dir.exists():
        print("android/ not found, skipping Android configuration.")
        return

    app_dir = android_dir / "app"
    kts_path = app_dir / "build.gradle.kts"
    groovy_path = app_dir / "build.gradle"

    if kts_path.exists():
        text = kts_path.read_text(encoding="utf-8")
        text = re.sub(r'namespace\s*=\s*"[^"]*"', f'namespace = "{APP_PACKAGE}"', text)
        text = re.sub(
            r'(defaultConfig\s*\{[\s\S]*?applicationId\s*=\s*)"[^"]*"',
            rf'\1"{APP_PACKAGE}"',
            text,
            count=1,
        )
        text = _ensure_gradle_block(text, "buildFeatures", [("resValues", "resValues = true")])
        text = _ensure_gradle_block(
            text,
            "lint",
            [
                ("checkReleaseBuilds", "checkReleaseBuilds = false"),
                ("abortOnError", "abortOnError = false"),
            ],
        )
        if 'create("mobile")' not in text:
            flavors_block = f'''
    flavorDimensions += "platform"
    productFlavors {{
        create("mobile") {{
            dimension = "platform"
            applicationId = "{APP_PACKAGE}"
            resValue("string", "app_name", "m.Movie")
        }}
        create("tv") {{
            dimension = "platform"
            applicationId = "{TV_APP_PACKAGE}"
            resValue("string", "app_name", "m.Movie TV")
        }}
    }}
'''
            if "    buildTypes {" in text:
                text = text.replace("    buildTypes {", flavors_block + "\n    buildTypes {", 1)
            else:
                text = re.sub(r"\n\}\s*$", "\n" + flavors_block + "\n}\n", text, count=1)
        text = text.replace("minSdk = flutter.minSdkVersion", "minSdk = maxOf(flutter.minSdkVersion, 21)")
        if _has_release_signing_env():
            text = _configure_kts_release_signing(text)
            print("Configured release signing in android/app/build.gradle.kts.")
        kts_path.write_text(text, encoding="utf-8")
        print("Updated android/app/build.gradle.kts with namespace, buildFeatures, lint, and mobile & tv flavors.")
    elif groovy_path.exists():
        text = groovy_path.read_text(encoding="utf-8")
        text = re.sub(r'namespace\s+"[^"]*"', f'namespace "{APP_PACKAGE}"', text)
        text = _ensure_gradle_block(text, "buildFeatures", [("resValues", "resValues true")])
        text = _ensure_gradle_block(
            text,
            "lint",
            [
                ("checkReleaseBuilds", "checkReleaseBuilds false"),
                ("abortOnError", "abortOnError false"),
            ],
        )
        if 'flavorDimensions "platform"' not in text:
            flavors_block = f'''
    flavorDimensions "platform"
    productFlavors {{
        mobile {{
            dimension "platform"
            applicationId "{APP_PACKAGE}"
            resValue "string", "app_name", "m.Movie"
        }}
        tv {{
            dimension "platform"
            applicationId "{TV_APP_PACKAGE}"
            resValue "string", "app_name", "m.Movie TV"
        }}
    }}
'''
            if "    buildTypes {" in text:
                text = text.replace("    buildTypes {", flavors_block + "\n    buildTypes {", 1)
        text = text.replace("minSdk = flutter.minSdkVersion", "minSdk = Math.max(flutter.minSdkVersion, 21)")
        text = text.replace("minSdkVersion flutter.minSdkVersion", "minSdkVersion Math.max(flutter.minSdkVersion, 21)")
        groovy_path.write_text(text, encoding="utf-8")
        print("Updated android/app/build.gradle with mobile & tv flavors.")

    # Main AndroidManifest.xml
    main_manifest = app_dir / "src" / "main" / "AndroidManifest.xml"
    if main_manifest.exists():
        manifest_text = main_manifest.read_text(encoding="utf-8")
        if "android.permission.INTERNET" not in manifest_text:
            manifest_text = manifest_text.replace(
                "<application",
                '    <uses-permission android:name="android.permission.INTERNET" />\n    <application',
                1,
            )
        if "android:usesCleartextTraffic" not in manifest_text:
            manifest_text = manifest_text.replace(
                "<application",
                '<application\n        android:usesCleartextTraffic="true"',
                1,
            )
        if "android:enableOnBackInvokedCallback" not in manifest_text:
            manifest_text = manifest_text.replace(
                "<application",
                '<application\n        android:enableOnBackInvokedCallback="true"',
                1,
            )
        manifest_text = re.sub(
            r'android:label="[^"]*"',
            'android:label="@string/app_name"',
            manifest_text,
            count=1,
        )
        manifest_text = re.sub(
            r'android:icon="[^"]*"',
            'android:icon="@mipmap/ic_launcher"',
            manifest_text,
            count=1,
        )
        if "android:roundIcon" not in manifest_text:
            manifest_text = manifest_text.replace(
                'android:icon="@mipmap/ic_launcher"',
                'android:icon="@mipmap/ic_launcher"\n        android:roundIcon="@mipmap/ic_launcher_round"',
                1,
            )
        main_manifest.write_text(manifest_text, encoding="utf-8")
        print("Updated android/app/src/main/AndroidManifest.xml.")

    # TV flavor AndroidManifest.xml
    tv_manifest_dir = app_dir / "src" / "tv"
    tv_manifest_dir.mkdir(parents=True, exist_ok=True)
    tv_manifest = tv_manifest_dir / "AndroidManifest.xml"
    tv_manifest.write_text(
        '''<manifest xmlns:android="http://schemas.android.com/apk/res/android">
    <uses-feature
        android:name="android.software.leanback"
        android:required="false" />
    <uses-feature
        android:name="android.hardware.touchscreen"
        android:required="false" />

    <application android:banner="@drawable/tv_banner">
        <activity
            android:name=".MainActivity"
            android:exported="true">
            <intent-filter>
                <action android:name="android.intent.action.MAIN" />
                <category android:name="android.intent.category.LEANBACK_LAUNCHER" />
            </intent-filter>
        </activity>
    </application>
</manifest>
''',
        encoding="utf-8",
    )
    print("Created android/app/src/tv/AndroidManifest.xml.")

    # TV Leanback banner (320x180)
    tv_drawable_dir = tv_manifest_dir / "res" / "drawable"
    tv_drawable_dir.mkdir(parents=True, exist_ok=True)
    tv_banner_path = tv_drawable_dir / "tv_banner.png"
    _make_tv_banner(logo_tight, bg_rgb).save(tv_banner_path, format="PNG")
    generated_icons.append(str(tv_banner_path.relative_to(ROOT)))

    # Android mipmap icons (legacy ic_launcher, round ic_launcher_round, adaptive foreground)
    res_dir = app_dir / "src" / "main" / "res"
    legacy_sizes = {
        "mipmap-mdpi": 48,
        "mipmap-hdpi": 72,
        "mipmap-xhdpi": 96,
        "mipmap-xxhdpi": 144,
        "mipmap-xxxhdpi": 192,
    }
    adaptive_sizes = {
        "mipmap-mdpi": 108,
        "mipmap-hdpi": 162,
        "mipmap-xhdpi": 216,
        "mipmap-xxhdpi": 324,
        "mipmap-xxxhdpi": 432,
    }
    for folder, size in legacy_sizes.items():
        d = res_dir / folder
        d.mkdir(parents=True, exist_ok=True)
        ic_path = d / "ic_launcher.png"
        icon2_rgb.resize((size, size), Image.Resampling.LANCZOS).save(ic_path, format="PNG")
        generated_icons.append(str(ic_path.relative_to(ROOT)))

        ic_round_path = d / "ic_launcher_round.png"
        _make_round_icon(icon2_rgb, size).save(ic_round_path, format="PNG")
        generated_icons.append(str(ic_round_path.relative_to(ROOT)))

        fg_size = adaptive_sizes[folder]
        fg_path = d / "ic_launcher_foreground.png"
        _make_adaptive_foreground(logo_tight, fg_size).save(fg_path, format="PNG")
        generated_icons.append(str(fg_path.relative_to(ROOT)))

    # Adaptive icon background color & XML descriptors
    values_dir = res_dir / "values"
    values_dir.mkdir(parents=True, exist_ok=True)
    bg_hex = f"#{bg_rgb[0]:02X}{bg_rgb[1]:02X}{bg_rgb[2]:02X}"
    colors_xml = values_dir / "colors.xml"
    colors_xml.write_text(
        f'''<?xml version="1.0" encoding="utf-8"?>
<resources>
    <color name="ic_launcher_background">{bg_hex}</color>
</resources>
''',
        encoding="utf-8",
    )
    generated_icons.append(str(colors_xml.relative_to(ROOT)))

    anydpi_dir = res_dir / "mipmap-anydpi-v26"
    anydpi_dir.mkdir(parents=True, exist_ok=True)
    adaptive_xml = '''<?xml version="1.0" encoding="utf-8"?>
<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
    <background android:drawable="@color/ic_launcher_background" />
    <foreground android:drawable="@mipmap/ic_launcher_foreground" />
</adaptive-icon>
'''
    for xml_name in ("ic_launcher.xml", "ic_launcher_round.xml"):
        xml_path = anydpi_dir / xml_name
        xml_path.write_text(adaptive_xml, encoding="utf-8")
        generated_icons.append(str(xml_path.relative_to(ROOT)))

    # MainActivity.kt in package com.manhvuarchitect.mmovie
    kotlin_root = app_dir / "src" / "main" / "kotlin"
    target_ma_dir = kotlin_root.joinpath(*APP_PACKAGE.split("."))
    target_ma_dir.mkdir(parents=True, exist_ok=True)
    target_ma_path = target_ma_dir / "MainActivity.kt"

    for old_ma in list((app_dir / "src" / "main").rglob("MainActivity.kt")):
        if old_ma.resolve() != target_ma_path.resolve():
            old_ma.unlink()
            parent = old_ma.parent
            while parent != kotlin_root and parent.is_dir():
                try:
                    parent.rmdir()
                    parent = parent.parent
                except OSError:
                    break

    target_ma_path.write_text(
        f'''package {APP_PACKAGE}

import android.app.UiModeManager
import android.content.Context
import android.content.pm.PackageManager
import android.content.res.Configuration
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {{
    private val channelName = "{METHOD_CHANNEL}"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {{
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler {{ call, result ->
                if (call.method == "isAndroidTv") {{
                    result.success(isTelevisionDevice())
                }} else {{
                    result.notImplemented()
                }}
            }}
    }}

    private fun isTelevisionDevice(): Boolean {{
        val uiModeManager = getSystemService(Context.UI_MODE_SERVICE) as? UiModeManager
        val isTvUiMode = uiModeManager?.currentModeType == Configuration.UI_MODE_TYPE_TELEVISION
        val hasLeanback = packageManager.hasSystemFeature(PackageManager.FEATURE_LEANBACK)
        return isTvUiMode || hasLeanback
    }}
}}
''',
        encoding="utf-8",
    )
    print(f"Configured {target_ma_path.relative_to(ROOT)} (package={APP_PACKAGE}, channel={METHOD_CHANNEL}).")


def configure_ios(icon2_rgb: Image.Image, generated_icons: list[str]) -> None:
    ios_dir = ROOT / "ios"
    if not ios_dir.exists():
        print("ios/ not found, skipping iOS configuration.")
        return

    # Update PRODUCT_BUNDLE_IDENTIFIER in project.pbxproj
    pbxproj = ios_dir / "Runner.xcodeproj" / "project.pbxproj"
    if pbxproj.exists():
        pbx_text = pbxproj.read_text(encoding="utf-8")
        pbx_text = re.sub(
            r"(PRODUCT_BUNDLE_IDENTIFIER\s*=\s*)([^;\n]+)(;)",
            lambda m: (
                f"{m.group(1)}{APP_PACKAGE}.RunnerTests{m.group(3)}"
                if m.group(2).strip().endswith(".RunnerTests")
                else f"{m.group(1)}{APP_PACKAGE}{m.group(3)}"
            ),
            pbx_text,
        )
        pbxproj.write_text(pbx_text, encoding="utf-8")
        print(f"Updated PRODUCT_BUNDLE_IDENTIFIER to {APP_PACKAGE} in project.pbxproj.")

    # Update Info.plist
    info_plist = ios_dir / "Runner" / "Info.plist"
    if info_plist.exists():
        with info_plist.open("rb") as f:
            data = plistlib.load(f)
        data["CFBundleDisplayName"] = "m.Movie"
        data["CFBundleName"] = "m.Movie"
        data["CFBundleIdentifier"] = "$(PRODUCT_BUNDLE_IDENTIFIER)"
        data["NSAppTransportSecurity"] = {"NSAllowsArbitraryLoads": True}
        data["UISupportedInterfaceOrientations"] = [
            "UIInterfaceOrientationPortrait",
            "UIInterfaceOrientationLandscapeLeft",
            "UIInterfaceOrientationLandscapeRight",
        ]
        data["UISupportedInterfaceOrientations~ipad"] = [
            "UIInterfaceOrientationPortrait",
            "UIInterfaceOrientationPortraitUpsideDown",
            "UIInterfaceOrientationLandscapeLeft",
            "UIInterfaceOrientationLandscapeRight",
        ]
        with info_plist.open("wb") as f:
            plistlib.dump(data, f)
        print("Updated ios/Runner/Info.plist.")

    podfile = ios_dir / "Podfile"
    if podfile.exists():
        pod_text = podfile.read_text(encoding="utf-8")
        pod_text = re.sub(
            r"#?\s*platform\s*:ios,\s*'[^']*'",
            "platform :ios, '13.0'",
            pod_text,
            count=1,
        )
        podfile.write_text(pod_text, encoding="utf-8")
        print("Updated ios/Podfile minimum iOS version to 13.0.")

    # Generate complete iOS AppIcon.appiconset from Icon2 (RGB only, no alpha channel) + Contents.json
    iconset = ios_dir / "Runner" / "Assets.xcassets" / "AppIcon.appiconset"
    iconset.mkdir(parents=True, exist_ok=True)
    for old_png in iconset.glob("*.png"):
        old_png.unlink()

    ios_specs = [
        ("iphone", "20x20", "2x", 40, "Icon-App-20x20@2x.png"),
        ("iphone", "20x20", "3x", 60, "Icon-App-20x20@3x.png"),
        ("iphone", "29x29", "1x", 29, "Icon-App-29x29@1x.png"),
        ("iphone", "29x29", "2x", 58, "Icon-App-29x29@2x.png"),
        ("iphone", "29x29", "3x", 87, "Icon-App-29x29@3x.png"),
        ("iphone", "40x40", "2x", 80, "Icon-App-40x40@2x.png"),
        ("iphone", "40x40", "3x", 120, "Icon-App-40x40@3x.png"),
        ("iphone", "60x60", "2x", 120, "Icon-App-60x60@2x.png"),
        ("iphone", "60x60", "3x", 180, "Icon-App-60x60@3x.png"),
        ("ipad", "20x20", "1x", 20, "Icon-App-20x20@1x.png"),
        ("ipad", "20x20", "2x", 40, "Icon-App-20x20@2x.png"),
        ("ipad", "29x29", "1x", 29, "Icon-App-29x29@1x.png"),
        ("ipad", "29x29", "2x", 58, "Icon-App-29x29@2x.png"),
        ("ipad", "40x40", "1x", 40, "Icon-App-40x40@1x.png"),
        ("ipad", "40x40", "2x", 80, "Icon-App-40x40@2x.png"),
        ("ipad", "76x76", "1x", 76, "Icon-App-76x76@1x.png"),
        ("ipad", "76x76", "2x", 152, "Icon-App-76x76@2x.png"),
        ("ipad", "83.5x83.5", "2x", 167, "Icon-App-83.5x83.5@2x.png"),
        ("ios-marketing", "1024x1024", "1x", 1024, "Icon-App-1024x1024@1x.png"),
    ]

    contents_images = []
    written_files = set()
    for idiom, size_str, scale_str, px_size, filename in ios_specs:
        contents_images.append({
            "size": size_str,
            "idiom": idiom,
            "filename": filename,
            "scale": scale_str,
        })
        if filename not in written_files:
            written_files.add(filename)
            out_path = iconset / filename
            icon2_rgb.resize((px_size, px_size), Image.Resampling.LANCZOS).convert("RGB").save(
                out_path, format="PNG"
            )
            generated_icons.append(str(out_path.relative_to(ROOT)))

    contents_path = iconset / "Contents.json"
    contents_path.write_text(
        json.dumps(
            {
                "images": contents_images,
                "info": {"version": 1, "author": "xcode"},
            },
            indent=2,
        ) + "\n",
        encoding="utf-8",
    )
    generated_icons.append(str(contents_path.relative_to(ROOT)))


def main() -> None:
    icon2_rgb, logo_tight, bg_rgb = _load_icon_sources()
    print(
        f"Loaded {ICON2_SOURCE.relative_to(ROOT)} & {ICON_FG_SOURCE.relative_to(ROOT)} "
        f"(sampled bg_rgb={bg_rgb}, logo_tight={logo_tight.size})."
    )
    generated_icons: list[str] = []
    configure_android(icon2_rgb, logo_tight, bg_rgb, generated_icons)
    configure_ios(icon2_rgb, generated_icons)
    print("Generated icon files:")
    for item in generated_icons:
        print(f"  - {item}")


if __name__ == "__main__":
    main()

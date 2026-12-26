#include "windowroundingconfig.hpp"

#include <qdir.h>
#include <qfile.h>
#include <qfileinfo.h>
#include <qlibraryinfo.h>

#include <KConfig>
#include <KConfigGroup>
#include <KSharedConfig>
#include <algorithm>
#include <cmath>

namespace caelestia::services {

namespace {

constexpr auto kEffectPluginFile = "kwin4_effect_shapecorners.so";

QStringList multiarchPluginDirs() {
    QStringList dirs;
    const QString qtPlugins = QLibraryInfo::path(QLibraryInfo::PluginsPath);
    if (!qtPlugins.isEmpty())
        dirs << qtPlugins + QStringLiteral("/kwin/effects/plugins");

    dirs << QStringLiteral("/usr/lib/qt6/plugins/kwin/effects/plugins")
         << QStringLiteral("/usr/lib64/qt6/plugins/kwin/effects/plugins")
         << QStringLiteral("/usr/local/lib/qt6/plugins/kwin/effects/plugins")
         << QStringLiteral("/usr/local/lib64/qt6/plugins/kwin/effects/plugins")
         << QStringLiteral("/usr/lib/x86_64-linux-gnu/qt6/plugins/kwin/effects/plugins")
         << QStringLiteral("/usr/lib/aarch64-linux-gnu/qt6/plugins/kwin/effects/plugins")
         << QStringLiteral("/usr/lib/arm-linux-gnueabihf/qt6/plugins/kwin/effects/plugins");
    dirs.removeDuplicates();
    return dirs;
}

void syncConfig(const KSharedConfig::Ptr& config) {
#if KCONFIG_VERSION_MAJOR > 6 || (KCONFIG_VERSION_MAJOR == 6 && KCONFIG_VERSION_MINOR >= 33)
    config->syncNow();
#else
    config->sync();
#endif
}

} // namespace

QStringList WindowRoundingConfig::effectPluginDirs() {
    return multiarchPluginDirs();
}

bool WindowRoundingConfig::pluginInstalled() {
    const QStringList dirs = effectPluginDirs();
    return std::ranges::any_of(dirs, [](const QString& dir) {
        return QFileInfo::exists(dir + QLatin1Char('/') + QLatin1String(kEffectPluginFile));
    });
}

QColor WindowRoundingConfig::normalizedOutline(const QColor& color) {
    QColor normalized = color.toRgb();
    normalized.setAlpha(255);
    return normalized;
}

bool WindowRoundingConfig::writeEffectConfig(
    bool enabled, int radius, const QColor& activeOutline, const QColor& inactiveOutline) {
    const int clamped = std::clamp(radius, 0, kMaxRadius);
    auto config = KSharedConfig::openConfig(QStringLiteral("kwinrc"), KConfig::NoGlobals);
    config->reparseConfiguration();

    KConfigGroup plugins = config->group(QStringLiteral("Plugins"));
    KConfigGroup rc = config->group(QStringLiteral("Round-Corners"));
    bool changed = false;

    const auto setBool = [&changed](KConfigGroup& group, const QString& key, bool value) {
        if (group.readEntry(key, !value) == value)
            return;
        group.writeEntry(key, value);
        changed = true;
    };
    const auto setInt = [&changed](KConfigGroup& group, const QString& key, int value) {
        if (group.readEntry(key, -1) == value)
            return;
        group.writeEntry(key, value);
        changed = true;
    };
    const auto setDouble = [&changed](KConfigGroup& group, const QString& key, double value) {
        if (std::abs(group.readEntry(key, -1.0) - value) < 0.0001)
            return;
        group.writeEntry(key, value);
        changed = true;
    };
    const auto setColor = [&changed](KConfigGroup& group, const QString& key, const QColor& value) {
        const QColor normalized = normalizedOutline(value);
        const QColor current = group.readEntry(key, QColor());
        if (current.isValid() && current.rgb() == normalized.rgb())
            return;
        group.writeEntry(key, normalized);
        changed = true;
    };

    setBool(plugins, QStringLiteral("kwin4_effect_shapecornersEnabled"), enabled);

    setInt(rc, QStringLiteral("Size"), clamped);
    setInt(rc, QStringLiteral("InactiveCornerRadius"), clamped);

    // Keep maximized and tiled windows rounded, but leave fullscreen windows square.
    setBool(rc, QStringLiteral("DisableRoundMaximize"), false);
    setBool(rc, QStringLiteral("DisableOutlineMaximize"), false);
    setBool(rc, QStringLiteral("DisableRoundTile"), false);
    setBool(rc, QStringLiteral("DisableOutlineTile"), false);
    setBool(rc, QStringLiteral("DisableRoundFullScreen"), true);
    setBool(rc, QStringLiteral("DisableOutlineFullScreen"), true);

    setBool(rc, QStringLiteral("UseNativeDecorationShadows"), true);

    setBool(rc, QStringLiteral("ActiveOutlineUseCustom"), true);
    setBool(rc, QStringLiteral("InactiveOutlineUseCustom"), true);
    setBool(rc, QStringLiteral("ActiveOutlineUsePalette"), false);
    setBool(rc, QStringLiteral("InactiveOutlineUsePalette"), false);
    setColor(rc, QStringLiteral("OutlineColor"), activeOutline);
    setColor(rc, QStringLiteral("InactiveOutlineColor"), inactiveOutline);
    setInt(rc, QStringLiteral("ActiveOutlineAlpha"), 255);
    setInt(rc, QStringLiteral("InactiveOutlineAlpha"), 255);
    // This fork rounds windows without drawing an outline around them.
    setDouble(rc, QStringLiteral("OutlineThickness"), 0.0);
    setDouble(rc, QStringLiteral("InactiveOutlineThickness"), 0.0);

    setBool(rc, QStringLiteral("OutlineIsGradient"), false);
    setBool(rc, QStringLiteral("InactiveOutlineIsGradient"), false);
    setDouble(rc, QStringLiteral("SecondOutlineThickness"), 0.0);
    setDouble(rc, QStringLiteral("InactiveSecondOutlineThickness"), 0.0);
    setBool(rc, QStringLiteral("SecondOutlineIsGradient"), false);
    setBool(rc, QStringLiteral("InactiveSecondOutlineIsGradient"), false);
    setDouble(rc, QStringLiteral("OuterOutlineThickness"), 0.0);
    setDouble(rc, QStringLiteral("InactiveOuterOutlineThickness"), 0.0);
    setBool(rc, QStringLiteral("OuterOutlineIsGradient"), false);
    setBool(rc, QStringLiteral("InactiveOuterOutlineIsGradient"), false);

    if (changed)
        syncConfig(config);
    return changed;
}

bool WindowRoundingConfig::setPluginEnabled(bool enabled) {
    auto config = KSharedConfig::openConfig(QStringLiteral("kwinrc"), KConfig::NoGlobals);
    config->reparseConfiguration();
    KConfigGroup plugins = config->group(QStringLiteral("Plugins"));
    if (plugins.readEntry(QStringLiteral("kwin4_effect_shapecornersEnabled"), !enabled) == enabled)
        return false;
    plugins.writeEntry(QStringLiteral("kwin4_effect_shapecornersEnabled"), enabled);
    syncConfig(config);
    return true;
}

QString WindowRoundingConfig::darklyStatePath() {
    QString state = qEnvironmentVariable("XDG_STATE_HOME");
    if (state.isEmpty())
        state = QDir::homePath() + QStringLiteral("/.local/state");
    return state + QStringLiteral("/caelestia/window-rounding-darkly");
}

bool WindowRoundingConfig::darklyStateExists() {
    return QFileInfo::exists(darklyStatePath());
}

bool WindowRoundingConfig::saveDarklyOriginal(bool original) {
    const QString path = darklyStatePath();
    if (QFileInfo::exists(path))
        return true;
    if (!QDir().mkpath(QFileInfo(path).absolutePath()))
        return false;
    QFile file(path);
    if (!file.open(QIODevice::WriteOnly | QIODevice::Truncate))
        return false;
    const QByteArray payload = original ? QByteArrayLiteral("true\n") : QByteArrayLiteral("false\n");
    if (file.write(payload) != payload.size()) {
        file.close();
        file.remove();
        return false;
    }
    file.close();
    return true;
}

bool WindowRoundingConfig::readDarklyRoundedCorners() {
    auto config = KSharedConfig::openConfig(QStringLiteral("darklyrc"), KConfig::NoGlobals);
    config->reparseConfiguration();
    return config->group(QStringLiteral("Windeco")).readEntry(QStringLiteral("RoundedCorners"), true);
}

bool WindowRoundingConfig::writeDarklyRoundedCorners(bool rounded) {
    auto config = KSharedConfig::openConfig(QStringLiteral("darklyrc"), KConfig::NoGlobals);
    config->reparseConfiguration();
    KConfigGroup windeco = config->group(QStringLiteral("Windeco"));
    if (windeco.readEntry(QStringLiteral("RoundedCorners"), !rounded) == rounded)
        return true;
    windeco.writeEntry(QStringLiteral("RoundedCorners"), rounded);
    syncConfig(config);
    return true;
}

bool WindowRoundingConfig::disableDarklyRounding() {
    if (!darklyStateExists() && !saveDarklyOriginal(readDarklyRoundedCorners()))
        return false;
    return writeDarklyRoundedCorners(false);
}

bool WindowRoundingConfig::restoreDarklyRoundedCorners() {
    const QString path = darklyStatePath();
    QFile file(path);
    if (!file.exists())
        return true;
    if (!file.open(QIODevice::ReadOnly))
        return false;
    const QString original = QString::fromUtf8(file.readAll()).trimmed();
    file.close();
    if (!writeDarklyRoundedCorners(original != QStringLiteral("false")))
        return false;
    return QFile::remove(path);
}

} // namespace caelestia::services

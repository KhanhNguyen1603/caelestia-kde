#include <KConfig>
#include <KConfigGroup>
#include <KSharedConfig>
#include <QColor>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QLibraryInfo>
#include <QStandardPaths>
#include <QTemporaryDir>
#include <QtTest>

#include "windowroundingbridge.hpp"
#include "windowroundingconfig.hpp"

namespace caelestia::services {

class WindowRoundingTest : public QObject {
    Q_OBJECT

private slots:

    void initTestCase() { QStandardPaths::setTestModeEnabled(true); }

    void disabledApplyWritesTheOwnedConfig() {
        QTemporaryDir configDir;
        QTemporaryDir stateDir;
        QVERIFY(configDir.isValid());
        QVERIFY(stateDir.isValid());
        qputenv("XDG_CONFIG_HOME", configDir.path().toUtf8());
        qputenv("XDG_STATE_HOME", stateDir.path().toUtf8());

        WindowRoundingBridge bridge;
        QVERIFY(bridge.apply(false, 20, QColor(QStringLiteral("#9bd0cc")), QColor(QStringLiteral("#514347"))));

        auto config = KSharedConfig::openConfig(QStringLiteral("kwinrc"), KConfig::NoGlobals);
        config->reparseConfiguration();
        const KConfigGroup plugins = config->group(QStringLiteral("Plugins"));
        const KConfigGroup rc = config->group(QStringLiteral("Round-Corners"));

        QCOMPARE(plugins.readEntry(QStringLiteral("kwin4_effect_shapecornersEnabled"), true), false);
        QCOMPARE(rc.readEntry(QStringLiteral("Size"), 0), 20);
        QCOMPARE(rc.readEntry(QStringLiteral("InactiveCornerRadius"), 0), 20);
        QCOMPARE(rc.readEntry(QStringLiteral("DisableRoundMaximize"), true), false);
        QCOMPARE(rc.readEntry(QStringLiteral("DisableRoundTile"), true), false);
        QCOMPARE(rc.readEntry(QStringLiteral("DisableRoundFullScreen"), false), true);
        QCOMPARE(rc.readEntry(QStringLiteral("DisableOutlineFullScreen"), false), true);
        QCOMPARE(rc.readEntry(QStringLiteral("OutlineThickness"), 1.0), 0.0);
        QCOMPARE(rc.readEntry(QStringLiteral("InactiveOutlineThickness"), 1.0), 0.0);
        QCOMPARE(rc.readEntry(QStringLiteral("SecondOutlineThickness"), 1.0), 0.0);
        QCOMPARE(rc.readEntry(QStringLiteral("InactiveSecondOutlineThickness"), 1.0), 0.0);
        QCOMPARE(rc.readEntry(QStringLiteral("OuterOutlineThickness"), 1.0), 0.0);
        QCOMPARE(rc.readEntry(QStringLiteral("InactiveOuterOutlineThickness"), 1.0), 0.0);
        QCOMPARE(rc.readEntry(QStringLiteral("ActiveOutlineAlpha"), 0), 255);
        QCOMPARE(rc.readEntry(QStringLiteral("InactiveOutlineAlpha"), 0), 255);
        QCOMPARE(rc.readEntry(QStringLiteral("ActiveOutlineUsePalette"), true), false);
        QCOMPARE(rc.readEntry(QStringLiteral("InactiveOutlineUsePalette"), true), false);
        QCOMPARE(rc.readEntry(QStringLiteral("OutlineColor"), QColor()), QColor(QStringLiteral("#9bd0cc")));
        QCOMPARE(rc.readEntry(QStringLiteral("InactiveOutlineColor"), QColor()), QColor(QStringLiteral("#514347")));
    }

    void radiusIsClamped() {
        QTemporaryDir configDir;
        QTemporaryDir stateDir;
        QVERIFY(configDir.isValid());
        QVERIFY(stateDir.isValid());
        qputenv("XDG_CONFIG_HOME", configDir.path().toUtf8());
        qputenv("XDG_STATE_HOME", stateDir.path().toUtf8());

        WindowRoundingBridge bridge;
        QVERIFY(bridge.apply(false, 500, QColor(Qt::red), QColor(Qt::blue)));
        auto config = KSharedConfig::openConfig(QStringLiteral("kwinrc"), KConfig::NoGlobals);
        config->reparseConfiguration();
        QCOMPARE(config->group(QStringLiteral("Round-Corners")).readEntry(QStringLiteral("Size"), 0), 100);

        QVERIFY(bridge.apply(false, -5, QColor(Qt::red), QColor(Qt::blue)));
        config->reparseConfiguration();
        QCOMPARE(config->group(QStringLiteral("Round-Corners")).readEntry(QStringLiteral("Size"), 0), 0);
    }

    void colorAlphaComesFromTheDedicatedKey() {
        QTemporaryDir configDir;
        QTemporaryDir stateDir;
        QVERIFY(configDir.isValid());
        QVERIFY(stateDir.isValid());
        qputenv("XDG_CONFIG_HOME", configDir.path().toUtf8());
        qputenv("XDG_STATE_HOME", stateDir.path().toUtf8());

        QColor translucent(QStringLiteral("#9bd0cc"));
        translucent.setAlpha(80);

        WindowRoundingBridge bridge;
        QVERIFY(bridge.apply(false, 20, translucent, QColor(Qt::black)));

        auto config = KSharedConfig::openConfig(QStringLiteral("kwinrc"), KConfig::NoGlobals);
        config->reparseConfiguration();
        const QColor stored =
            config->group(QStringLiteral("Round-Corners")).readEntry(QStringLiteral("OutlineColor"), QColor());
        QCOMPARE(stored.alpha(), 255);
        QCOMPARE(stored.rgb(), QColor(QStringLiteral("#9bd0cc")).rgb());
    }

    void pluginDirectoriesCoverRuntimeAndMultiarchLayouts() {
        const QStringList dirs = WindowRoundingConfig::effectPluginDirs();
        QVERIFY(!dirs.isEmpty());
        const QString runtimeDir =
            QLibraryInfo::path(QLibraryInfo::PluginsPath) + QStringLiteral("/kwin/effects/plugins");
        QVERIFY(dirs.contains(runtimeDir));
        QVERIFY(dirs.contains(QStringLiteral("/usr/lib/x86_64-linux-gnu/qt6/plugins/kwin/effects/plugins")));
        QVERIFY(dirs.contains(QStringLiteral("/usr/lib/aarch64-linux-gnu/qt6/plugins/kwin/effects/plugins")));
    }

    void effectConfigIsWrittenOnlyWhenItChanges() {
        QTemporaryDir configDir;
        QTemporaryDir stateDir;
        QVERIFY(configDir.isValid());
        QVERIFY(stateDir.isValid());
        qputenv("XDG_CONFIG_HOME", configDir.path().toUtf8());
        qputenv("XDG_STATE_HOME", stateDir.path().toUtf8());

        const QColor active(QStringLiteral("#9bd0cc"));
        const QColor inactive(QStringLiteral("#514347"));
        QVERIFY(WindowRoundingConfig::writeEffectConfig(false, 20, active, inactive));
        QVERIFY(!WindowRoundingConfig::writeEffectConfig(false, 20, active, inactive));
        QVERIFY(WindowRoundingConfig::setPluginEnabled(true));
        QVERIFY(!WindowRoundingConfig::setPluginEnabled(true));

        auto config = KSharedConfig::openConfig(QStringLiteral("kwinrc"), KConfig::NoGlobals);
        config->reparseConfiguration();
        QCOMPARE(config->group(QStringLiteral("Plugins"))
                     .readEntry(QStringLiteral("kwin4_effect_shapecornersEnabled"), false),
            true);
    }

    void darklyRoundingStateSurvivesRepeatedApplies() {
        QTemporaryDir configDir;
        QTemporaryDir stateDir;
        QVERIFY(configDir.isValid());
        QVERIFY(stateDir.isValid());
        qputenv("XDG_CONFIG_HOME", configDir.path().toUtf8());
        qputenv("XDG_STATE_HOME", stateDir.path().toUtf8());

        auto darkly = KSharedConfig::openConfig(QStringLiteral("darklyrc"), KConfig::NoGlobals);
        darkly->group(QStringLiteral("Windeco")).writeEntry(QStringLiteral("RoundedCorners"), true);
        darkly->sync();

        QVERIFY(WindowRoundingConfig::disableDarklyRounding());
        QVERIFY(WindowRoundingConfig::darklyStateExists());
        QVERIFY(!WindowRoundingConfig::readDarklyRoundedCorners());
        QVERIFY(WindowRoundingConfig::disableDarklyRounding());
        QVERIFY(WindowRoundingConfig::restoreDarklyRoundedCorners());
        QVERIFY(WindowRoundingConfig::readDarklyRoundedCorners());
        QVERIFY(!WindowRoundingConfig::darklyStateExists());
    }

    void restoringDarklyRoundingUsesTheSavedValue() {
        QTemporaryDir configDir;
        QTemporaryDir stateDir;
        QVERIFY(configDir.isValid());
        QVERIFY(stateDir.isValid());
        qputenv("XDG_CONFIG_HOME", configDir.path().toUtf8());
        qputenv("XDG_STATE_HOME", stateDir.path().toUtf8());

        auto darkly = KSharedConfig::openConfig(QStringLiteral("darklyrc"), KConfig::NoGlobals);
        darkly->group(QStringLiteral("Windeco")).writeEntry(QStringLiteral("RoundedCorners"), true);
        darkly->sync();

        const QString statePath = stateDir.path() + QStringLiteral("/caelestia/window-rounding-darkly");
        QVERIFY(QDir().mkpath(QFileInfo(statePath).absolutePath()));
        {
            QFile file(statePath);
            QVERIFY(file.open(QIODevice::WriteOnly));
            file.write("false\n");
        }

        WindowRoundingBridge bridge;
        QVERIFY(bridge.apply(false, 20, QColor(Qt::red), QColor(Qt::blue)));

        auto check = KSharedConfig::openConfig(QStringLiteral("darklyrc"), KConfig::NoGlobals);
        check->reparseConfiguration();
        QCOMPARE(check->group(QStringLiteral("Windeco")).readEntry(QStringLiteral("RoundedCorners"), true), false);
        QVERIFY(!QFileInfo::exists(statePath));
    }
};

} // namespace caelestia::services

QTEST_MAIN(caelestia::services::WindowRoundingTest)

#include "windowrounding-test.moc"

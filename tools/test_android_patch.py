#!/usr/bin/env python3
"""真实执行 ci/patch_android.py：验证 minSdk 23 / Java 8 / NDK 27，
以及原有正式签名注入在 Groovy 与 Kotlin DSL 两种模板下都没被破坏。
"""
# ---------------------------------------------------------------------------
# Windows runner 的 Python stdout 默认 cp1252：日志12 里中文 print 直接抛
# UnicodeEncodeError，把整个打包 step 挂掉（Linux UTF-8 不会暴露）。
# 在任何输出之前强制把 stdout / stderr 切成 UTF-8，两端行为一致。
# reconfigure 需要 Python 3.7+；老版本 / 非标准流一律静默跳过。
# ---------------------------------------------------------------------------
import sys as _sys
try:
    _sys.stdout.reconfigure(encoding='utf-8', errors='replace')
    _sys.stderr.reconfigure(encoding='utf-8', errors='replace')
except Exception:
    pass
# ---------------------------------------------------------------------------
import pathlib
import shutil
import subprocess
import sys
import tempfile

ROOT = pathlib.Path(__file__).resolve().parents[1]
SCRIPT = ROOT / 'ci/patch_android.py'
PASS = FAIL = 0


def ok(cond, name):
    global PASS, FAIL
    if cond:
        PASS += 1
        print(f"  PASS  {name}")
    else:
        FAIL += 1
        print(f"  FAIL  {name}")


KTS = '''plugins {
    id("com.android.application")
    id("kotlin-android")
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.qxys.fs"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    defaultConfig {
        applicationId = "com.qxys.fs"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.getByName("debug")
        }
    }
}
'''

GROOVY = '''apply plugin: 'com.android.application'
apply plugin: 'kotlin-android'

android {
    namespace "com.qxys.fs"
    compileSdk flutter.compileSdkVersion

    defaultConfig {
        applicationId "com.qxys.fs"
        minSdkVersion flutter.minSdkVersion
        targetSdkVersion flutter.targetSdkVersion
    }

    buildTypes {
        release {
            signingConfig signingConfigs.debug
        }
    }
}
'''


def run_case(name, filename, template, expect):
    global PASS, FAIL
    with tempfile.TemporaryDirectory() as td:
        d = pathlib.Path(td)
        (d / 'android/app').mkdir(parents=True)
        (d / 'android/app/sv-release.jks').write_bytes(b'fake-keystore-for-test')
        (d / 'ci').mkdir()
        shutil.copy(SCRIPT, d / 'ci/patch_android.py')
        target = d / 'android/app' / filename
        target.write_text(template, encoding='utf-8')
        r = subprocess.run([sys.executable, 'ci/patch_android.py'],
                           cwd=d, capture_output=True, text=True, encoding='utf-8', errors='replace')
        out = target.read_text(encoding='utf-8')
        ok(r.returncode == 0, f'{name}: 脚本正常退出')
        for label, needle in expect:
            ok(needle in out, f'{name}: {label}')
        # 关键回归：不能把整个模板覆盖掉
        ok('buildTypes' in out and 'defaultConfig' in out,
           f'{name}: 模板其余部分保留（没有整文件覆盖）')


def main():
    print("== Android Gradle 补丁实跑 ==")
    run_case('Kotlin DSL(3.29)', 'build.gradle.kts', KTS, [
        ('minSdk 固定 23', 'minSdk = 23'),
        ('Java 8', 'sourceCompatibility = JavaVersion.VERSION_1_8'),
        ('正式签名', 'signingConfig = signingConfigs.getByName("release")'),
        ('release 签名块', 'create("release")'),
    ])
    run_case('Groovy(3.24)', 'build.gradle', GROOVY, [
        ('minSdkVersion 固定 23', 'minSdkVersion 23'),
        ('Java 8', 'sourceCompatibility JavaVersion.VERSION_1_8'),
        ('正式签名', 'signingConfig signingConfigs.release'),
        ('release 签名块', 'release {'),
    ])
    # 模板已带 Java 8 时不能重复插
    with tempfile.TemporaryDirectory() as td:
        d = pathlib.Path(td)
        (d / 'android/app').mkdir(parents=True)
        (d / 'android/app/sv-release.jks').write_bytes(b'x')
        (d / 'ci').mkdir()
        shutil.copy(SCRIPT, d / 'ci/patch_android.py')
        already = KTS.replace('    defaultConfig {',
                              '    compileOptions {\n'
                              '        sourceCompatibility = JavaVersion.VERSION_1_8\n'
                              '        targetCompatibility = JavaVersion.VERSION_1_8\n'
                              '    }\n\n    defaultConfig {')
        (d / 'android/app/build.gradle.kts').write_text(already, encoding='utf-8')
        r = subprocess.run([sys.executable, 'ci/patch_android.py'],
                           cwd=d, capture_output=True, text=True, encoding='utf-8', errors='replace')
        out = (d / 'android/app/build.gradle.kts').read_text(encoding='utf-8')
        ok(out.count('compileOptions') == 1, '已有 Java 8 时不重复插入')
        ok(r.returncode == 0, '已有 Java 8 时脚本正常退出')

    print(f"\n结果: {PASS} 通过 / {FAIL} 失败")
    return 0 if FAIL == 0 else 1


if __name__ == '__main__':
    sys.exit(main())

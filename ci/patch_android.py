#!/usr/bin/env python3
# 在 flutter create 生成的 Android 模板里注入正式签名。
#
# 签名文件已随仓库内置：ci/android/sv-release.jks（别名 qxys）。
# workflow 会先把它复制到 android/app/sv-release.jks，再调用本脚本。
# 口令/别名直接作为字面量写进 gradle，不依赖 GitHub Secrets / 运行时 env。
# 若同名环境变量存在则优先覆盖（方便以后换签名，不影响当前默认行为）。
#
# 兼容两种模板：
#   - build.gradle      -> Groovy（Flutter 3.24 生成）
#   - build.gradle.kts  -> Kotlin DSL（Flutter 3.29 生成）
#
# 绝不覆盖整个 gradle 文件：第一轮日志里的
#   [!] Your app is using an unsupported Gradle project
# 就是手写 gradle 盖掉标准骨架触发的。这里只做两处最小插入。
# ---------------------------------------------------------------------------
# Windows runner 的 Python stdout 默认 cp1252：中文 print 会抛
# UnicodeEncodeError 把打包 step 挂掉（日志12）。输出前强制切 UTF-8。
# ---------------------------------------------------------------------------
import sys as _sys
try:
    _sys.stdout.reconfigure(encoding='utf-8', errors='replace')
    _sys.stderr.reconfigure(encoding='utf-8', errors='replace')
except Exception:
    pass
# ---------------------------------------------------------------------------
import json
import os
import pathlib
import re

DEFAULT_CRED = {
    'SV_JKS_PASSWORD': 'liang123456',
    'SV_JKS_ALIAS': 'qxys',
    'SV_KEY_PASSWORD': 'liang123456',
}


def cred(key):
    # 返回值 + 可直接嵌入 gradle 的字面量（环境变量优先）
    v = (os.environ.get(key) or '').strip() or DEFAULT_CRED[key]
    return v, json.dumps(v, ensure_ascii=False)


kts = pathlib.Path('android/app/build.gradle.kts')
groovy = pathlib.Path('android/app/build.gradle')

if kts.exists():
    target, is_kts = kts, True
elif groovy.exists():
    target, is_kts = groovy, False
else:
    print('WARN: 未找到 app 级 gradle 文件，跳过签名注入')
    raise SystemExit(0)

s = target.read_text(encoding='utf-8')
print('目标模板:', target, '| 类型:', 'Kotlin DSL' if is_kts else 'Groovy')

# 可选：覆盖 applicationId
# 包名集中在这一行：flutter create --org com.qxys --project-name fs 会生成
# com.qxys.fs，这里再显式写回一次，避免将来 create 参数被改而悄悄换了包名。
app_id = (os.environ.get('SV_APP_ID') or '').strip() or 'com.qxys.fs'
if app_id:
    s2 = re.sub(r'applicationId\s*(?:=?\s*)"[^"]*"',
                ('applicationId = "%s"' if is_kts else 'applicationId "%s"') % app_id,
                s, count=1)
    if s2 != s:
        print('applicationId 已设为', app_id)
        s = s2

jks = pathlib.Path('android/app/sv-release.jks')
if not jks.exists():
    print('ERROR: android/app/sv-release.jks 不存在，签名注入跳过')
    print('       （workflow 应先执行「放置内置签名文件」步骤）')
    raise SystemExit(0)

store_pw, store_pw_lit = cred('SV_JKS_PASSWORD')
alias, alias_lit = cred('SV_JKS_ALIAS')
key_pw, key_pw_lit = cred('SV_KEY_PASSWORD')
print('正式签名: alias=%s, keystore=%d bytes' % (alias, jks.stat().st_size))

# 注意：模板里本来就有 `signingConfig = signingConfigs.getByName("debug")`
# 这种"引用"，不能用 `'signingConfigs' in s` 判断，否则会误以为已定义而跳过插入。
# 只认真正的定义块 `signingConfigs {`。
if not re.search(r'signingConfigs\s*\{', s):
    if is_kts:
        block = '''
    signingConfigs {
        create("release") {
            storeFile = file("sv-release.jks")
            storePassword = %s
            keyAlias = %s
            keyPassword = %s
        }
    }
''' % (store_pw_lit, alias_lit, key_pw_lit)
    else:
        block = '''
    signingConfigs {
        release {
            storeFile file("sv-release.jks")
            storePassword %s
            keyAlias %s
            keyPassword %s
        }
    }
''' % (store_pw_lit, alias_lit, key_pw_lit)
    m = re.search(r'\nandroid\s*\{\s*\n', s)
    if m:
        s = s[:m.end()] + block + s[m.end():]
        print('已插入 signingConfigs.release（字面量口令）')
    else:
        print('ERROR: 未定位到 android { 块，无法注入签名')
        raise SystemExit(1)

# ---------------------------------------------------------------------------
# media_kit / 现代 Flutter 插件的 Android 基线：
#   1) minSdkVersion >= 23（Flutter 模板默认是 flutter.minSdkVersion=21）
#   2) Java 8 编译选项（多个原生插件的 jar 用了接口静态方法）
# 两者都只做最小替换：模板已带 Java 8 就跳过，绝不覆盖整个 gradle。
# Windows 端不编译 android/build.gradle，不受影响。
# ---------------------------------------------------------------------------
if is_kts:
    s2 = re.sub(r'minSdk\s*=\s*flutter\.minSdkVersion',
                'minSdk = 23', s, count=1)
else:
    s2 = re.sub(r'minSdkVersion\s+flutter\.minSdkVersion',
                'minSdkVersion 23', s, count=1)
if s2 != s:
    print('minSdkVersion 已固定为 23（media_kit 基线）')
    s = s2
else:
    print('WARN: 未命中 minSdk 模板行（可能已是 23），跳过')

# ---------------------------------------------------------------------------
# gradle 明确提示项目 NDK 26.3 而 media_kit / path_provider /
# shared_preferences 等插件要求 27.0.12077973。
# 虽是警告不是致命错，但按官方建议固定到最高版本，避免原生库链接踩坑。
# 只在模板仍是 flutter.ndkVersion 时替换；已显式指定则不覆盖。
# ---------------------------------------------------------------------------
if is_kts:
    n2 = re.sub(r'ndkVersion\s*=\s*flutter\.ndkVersion',
                'ndkVersion = "27.0.12077973"', s, count=1)
else:
    n2 = re.sub(r'ndkVersion\s+flutter\.ndkVersion',
                'ndkVersion "27.0.12077973"', s, count=1)
if n2 != s:
    print('ndkVersion 已固定为 27.0.12077973（插件要求）')
    s = n2
else:
    print('WARN: 未命中 ndkVersion 模板行（可能已显式指定），跳过')

if not re.search(r'compileOptions\s*\{', s):
    if is_kts:
        block = '''
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_1_8
        targetCompatibility = JavaVersion.VERSION_1_8
    }
'''
    else:
        block = '''
    compileOptions {
        sourceCompatibility JavaVersion.VERSION_1_8
        targetCompatibility JavaVersion.VERSION_1_8
    }
'''
    m = re.search(r'\nandroid\s*\{\s*\n', s)
    if m:
        s = s[:m.end()] + block + s[m.end():]
        print('已插入 compileOptions Java 8')
    else:
        print('WARN: 未定位 android { 块，跳过 Java 8 注入')
else:
    print('模板已带 compileOptions，跳过注入')

if is_kts:
    s2 = s.replace(
        'signingConfig = signingConfigs.getByName("debug")',
        'signingConfig = signingConfigs.getByName("release")')
else:
    s2 = re.sub(
        r'signingConfig\s*(?:=?\s*)signingConfigs\.debug',
        'signingConfig signingConfigs.release', s)

if s2 == s:
    print('WARN: 未命中 release 的 debug signingConfig 行，请检查模板版本')
    print('      （构建仍会用 debug 签名，不会失败）')
else:
    s = s2
    print('release 已切换到正式签名')

target.write_text(s, encoding='utf-8')
print(target, '已更新')

#!/usr/bin/env python3
"""Offline UI source contracts and destructive-in-memory negative controls.
This is NOT Swift typechecking, UIKit execution, or screenshot parity approval.
"""
import argparse, json, re
from pathlib import Path

NAMES = ['TPSettingsRoot.swift', 'TPSettingsComponents.swift', 'TPSettingsDock.swift',
         'TPSettingsOptionRow.swift', 'TPSettingsCatalog.swift', 'TPConnectedSettings.swift']

def contracts(s):
    r,c,d,o,k,h = [s[n] for n in NAMES]
    detail = c.split('struct TPSettingsApplicationDetail: View {',1)[-1]
    hero = c.split('struct TPSettingsHero: View {',1)[-1].split('struct TPSettingsApplicationImage:',1)[0]
    row = c.split('struct TPSettingsApplicationRow: View {',1)[-1].split('struct TPSettingsApplicationDetail:',1)[0]
    checks = {
        'theme_factory_once': h.count('TPSettingsTheme.nextSession()') == 1 and h.index('TPSettingsTheme.nextSession()') > h.index('func makeViewController(forRuntime:'),
        'theme_environment': '.environment(\\.tpSettingsTheme, sessionTheme)' in h and '@Environment(\\.tpSettingsTheme) private var sessionTheme' in r,
        'no_view_init_rotation': 'nextSession()' not in r and 'nextSession()' not in d and 'nextSession()' not in o,
        'fixed_preview_theme': 'static let defaultValue = TPSettingsTheme.palettes[0]' in c,
        'palette_cycle': 'lastSession = (lastSession + 1) % palettes.count' in c and 'precondition(Thread.isMainThread' in c,
        'every_row_subtitle': 'Text(subtitle)' in o and 'tp.option.subtitle.' in o and '原版 preference 与当前 consumer' not in o,
        'honest_unavailable': 'if !option.connection.isConnected' in o and '尚未接通' in o and '.disabled(!option.connection.isConnected)' in o,
        'keyboard_modify': '(.modify, "键盘位置"' in k and '(.modify, "键盘避让"' in k,
        'one_position_only': k.count('case .builtinEnabled:') == 1 and all(x not in k for x in ('builtinMode','expandOnKeyboard','portraitExpansion','landscapeExpansion','(.keyboard,')),
        'position_request_not_effect': all(x in o for x in ('case .originalStored = option.connection', 'Picker("键盘位置"', 'Text("内置").tag(true)', 'Text("外置").tag(false)', 'value: .flag(next)', 'tp.keyboard.position')) and '当前仅保存偏好' in k,
        'three_app_toggles': detail.count('applicationToggle("') == 3 and all('applicationToggle("'+t+'"' in detail for t in ['浮窗激活','跳转伪装','修改窗口比例']),
        'activation_independent': '.setApplicationEnabled(bundleID: id, enabled: $0)' in detail and '.setApplicationShortcut(' not in detail,
        'interception_independent': '.setApplicationInterception(bundleID: id, enabled: $0)' in detail,
        'ratio_independent': '.setApplicationRatio(bundleID: id, mode: $0 ? .custom : .native)' in detail,
        'global_defaults': 'preferences.applicationActivation[id] ?? globalActivation' in detail and 'preferences.applicationInterception[id] ?? globalInterception' in detail,
        'capability_gates': 'connected: application.connection.isConnected && activationConnection.isConnected' in detail and 'connected: application.connection.isConnected && interceptionConnection.isConnected' in detail and 'connected: ratioConnection.isConnected' in detail,
        'root_capabilities': 'globalActivation: optionFlag(.floatingActivation)' in r and 'interceptionConnection: optionConnection(.interceptor)' in r,
        'shortcut_only_directory': '.setApplicationShortcut(bundleID: application.bundleID' in row,
        'six_carrier_fields': all('"'+t+'"' in r for t in ['半径','图标宽度','旋转角','尾角']) and all(n in r for n in ['.ringAutoPin.rawValue','.ringIconExpansion.rawValue']),
        'fan_upper_leading': '(point.x - extent.minX) * fit' in c and '(point.y - extent.minY) * fit' in c and '.prefix(' not in hero,
        'drag_not_rebuilt': '.id(revision)' not in hero and 'transaction.animation = nil' in hero,
        'local_slider_transactions': '.transaction { $0.animation = nil }' in o and '.transaction { $0.animation = nil }' in r,
        'reduce_motion': 'reduceMotion ? nil : .interactiveSpring' in c and 'reduceMotion ? .opacity' in c and 'TPSettingsMotion.spring(reduceMotion: reduceMotion)' in d,
        'dynamic_text': '@ScaledMetric' in r and '@ScaledMetric' in o and 'dynamicTypeSize.isAccessibilitySize' in r,
        'no_global_implicit_animation': not re.search(r'\.animation\([^\n]*(?:snapshot|preferences|revision)',r+o+d),
        'no_forced_layout_or_gesture_policy': all(t not in r+c+d+o+h for t in ['layoutIfNeeded(', 'gestureRecognizerShouldBegin', 'require(toFail:', 'Timer.publish', 'repeatForever(']),
        'no_original_domains': all(t not in r+c+d+o+k+h for t in ['com.nx.stheno','UserDefaults(suiteName:']),
        'same_page_global_exits_detail': 'if action == .openGlobal { detailID = nil; carrierDetails = false; editingEdges = false }' in r,
    }
    return [name for name,ok in checks.items() if not ok]

def main():
    p=argparse.ArgumentParser(); p.add_argument('--stage',type=Path,required=True); a=p.parse_args()
    s={n:(a.stage/'ui'/n).read_text() for n in NAMES}
    failures=contracts(s)
    mutations=[
        ('TPConnectedSettings.swift','TPSettingsTheme.nextSession()','TPSettingsTheme.palettes[0]','theme_factory_once'),
        ('TPSettingsRoot.swift','@Environment(\\.tpSettingsTheme) private var sessionTheme','private var sessionTheme = TPSettingsTheme.palettes[0]','theme_environment'),
        ('TPSettingsOptionRow.swift','Text(subtitle)','Text("")','every_row_subtitle'),
        ('TPSettingsOptionRow.swift','if !option.connection.isConnected','if false','honest_unavailable'),
        ('TPSettingsCatalog.swift','(.modify, "键盘位置"','(.keyboard, "键盘位置"','keyboard_modify'),
        ('TPSettingsCatalog.swift','case builtinEnabled','case builtinEnabled, builtinMode','one_position_only'),
        ('TPSettingsOptionRow.swift','Text("外置").tag(false)','Text("外置").tag(true)','position_request_not_effect'),
        ('TPSettingsOptionRow.swift','value: .flag(next)','value: .flag(!next)','position_request_not_effect'),
        ('TPSettingsComponents.swift','.setApplicationEnabled(bundleID: id, enabled: $0)','.setApplicationShortcut(bundleID: id, enabled: $0)','activation_independent'),
        ('TPSettingsComponents.swift','preferences.applicationActivation[id] ?? globalActivation','false','global_defaults'),
        ('TPSettingsComponents.swift','application.connection.isConnected && interceptionConnection.isConnected','true','capability_gates'),
        ('TPSettingsComponents.swift','transaction.animation = nil','transaction.animation = .default','drag_not_rebuilt'),
        ('TPSettingsRoot.swift','.transaction { $0.animation = nil }','.transaction { $0.animation = .default }','local_slider_transactions'),
        ('TPSettingsComponents.swift','reduceMotion ? nil : .interactiveSpring','false ? nil : .interactiveSpring','reduce_motion'),
        ('TPSettingsComponents.swift','(point.x - extent.minX) * fit','size.width / 2','fan_upper_leading'),
    ]
    escaped=[]
    for name,old,new,expected in mutations:
        assert old in s[name], (name,old)
        m=dict(s);m[name]=m[name].replace(old,new,1)
        if expected not in contracts(m): escaped.append(expected)
    report={'status':'SETTINGS_UI_SOURCE_CONTRACT_PASS' if not failures and not escaped else 'FAIL',
            'contracts':28,'negative_controls':len(mutations),'failures':failures,'escaped':escaped,
            'swiftTypechecked':False,'UIKitExecuted':False,'visualParityVerified':False}
    print(json.dumps(report,ensure_ascii=False,indent=2))
    return 1 if failures or escaped else 0
if __name__=='__main__': raise SystemExit(main())

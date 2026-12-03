#import "Localization.h"
static NSString *currentLanguage;
NSString *BSNormalizeLanguage(id value) {
    if (![value isKindOfClass:NSString.class]) return nil;
    NSString *code=[value lowercaseString];
    if ([code hasPrefix:@"zh"]) return @"zh-CN";
    if ([code hasPrefix:@"en"]) return @"en";
    return nil;
}
NSString *BSLanguageForPreferredLanguages(NSArray *languages) {
    for (id language in languages) {NSString *code=BSNormalizeLanguage(language);if(code)return code;}
    return @"en";
}
NSString *BSCurrentUILanguage(void) { return currentLanguage ?: BSLanguageForPreferredLanguages(NSLocale.preferredLanguages); }
void BSSetUILanguage(NSString *language) { currentLanguage=BSNormalizeLanguage(language) ?: BSLanguageForPreferredLanguages(NSLocale.preferredLanguages); }
NSString *BSL(NSString *key) {
    if (!key) return nil;
    static NSDictionary *english;
    static dispatch_once_t once;
    dispatch_once(&once,^{english=@{
        @"自动保存":@"AutoSave",
        @"自动保存（每 %@ %@）":@"AutoSave (every %@ %@)",
        @"启用自动保存":@"Enable AutoSave",
        @"设置保存间隔…":@"Set save interval…",
        @"立即保存当前项目":@"Save current project now",
        @"等待下次保存":@"Waiting for the next save",
        @"新项目请先手动保存一次":@"Save a new project manually once first",
        @"自动保存设置":@"AutoSave settings",
        @"定时保存当前 .3mf 项目。有对话框或正在输入文字时会推迟；新项目请先手动保存一次。\n可设置 1 分钟至 30 天。":@"Save the current .3mf project periodically. Saving is deferred during dialogs or text entry. Save a new project manually once first.\nChoose an interval from 1 minute to 30 days.",
        @"保存设置":@"Save settings",
        @"取消":@"Cancel",
        @"每":@"Every",
        @"分钟":@"minutes",
        @"小时":@"hours",
        @"请输入有效数字，保存间隔必须在 1 分钟至 30 天之间。":@"Enter a valid number. The save interval must be between 1 minute and 30 days.",
        @"自动保存已暂停":@"AutoSave is paused",
        @"尚无保存位置，请先手动保存一次":@"No saved location yet. Save the project manually once first.",
        @"正在操作，稍后重试":@"Busy; saving will be retried shortly",
        @"当前项目没有未保存的修改":@"The current project has no unsaved changes",
        @"无法找到保存命令":@"The Save Project command could not be found",
        @"已执行保存，正在确认…":@"Save requested; checking the result…",
        @"保存命令未执行":@"The save command did not run",
        @"上次保存：":@"Last saved: ",
        @"尚未确认保存成功，请检查项目":@"Saving could not be confirmed. Please check the project.",
        @"无法保存自动保存设置":@"Could not save AutoSave settings",
        @"无法保存语言设置":@"Could not save the language preference",
        @"请检查插件目录的写入权限。":@"Check write access to the plugin directory.",
        @"请检查插件目录是否存在、磁盘空间和写入权限。":@"Check that the plugin directory exists and that there is enough disk space and write access.",
        @"不支持的界面语言。":@"Unsupported interface language.",
        @"好":@"OK",
        @"BambuStudioAutoSave · 拓竹自动保存":@"BambuStudioAutoSave · AutoSave for Bambu Studio",
        @"默认每 3 分钟保存当前 .3mf 项目。安装后在拓竹“文件 → 自动保存”中修改分钟或小时间隔。\n\n这是非官方内部扩展，会保留原媒体组件及恢复备份；官方主程序和网络组件保持原样。拓竹插件更新后可能需要重新安装。\n\n安装或卸载前，请先保存所有项目并退出所有拓竹实例。":@"Save the current .3mf project every 3 minutes by default. After installation, choose File → AutoSave in Bambu Studio to change the interval in minutes or hours.\n\nThis is an unofficial internal extension. Original media components and recovery backups are retained; the official application and network component are preserved. An official plugin update may require reinstalling this extension.\n\nBefore installing or removing the extension, save your work and quit every Bambu Studio instance.",
        @"问题及交流：":@"Questions & discussion: ",
        @"安装 / 修复":@"Install / Repair",
        @"卸载 / 恢复":@"Uninstall / Restore",
        @"当前拓竹版本未通过兼容性检查。":@"This Bambu Studio version is not supported.",
        @"安装包校验失败。":@"Installer integrity check failed.",
        @"安装需要 /Applications 中官方签名的 Bambu Studio 2.9.1.70（Apple 芯片 Mac）及完整安装包。升级后仍可选择“卸载 / 恢复”。":@"Installation requires the officially signed Bambu Studio 2.9.1.70 in /Applications on an Apple silicon Mac, and an intact installer. Uninstall / Restore remains available after a Bambu Studio upgrade.",
        @"请先保存项目并退出拓竹":@"Save your work and quit Bambu Studio first",
        @"检测到拓竹仍在运行。请保存所有项目、退出所有拓竹实例，再重新打开安装器。":@"Bambu Studio is still running. Save all projects, quit every Bambu Studio instance, and open the installer again.",
        @"请先安装官方网络插件":@"Install the official network plugin first",
        @"未找到通过官方签名校验的网络插件。请先在拓竹内完成官方网络插件安装，再退出拓竹并安装此扩展。":@"A valid officially signed network plugin was not found. Install the official network plugin in Bambu Studio first, then quit Bambu Studio and install this extension.",
        @"操作未完成":@"Operation incomplete",
        @"现有备份已保留，请检查目录权限。":@"Existing backups have been retained. Please check directory permissions.",
        @"安装完成":@"Installation complete",
        @"现在打开 Bambu Studio，在“文件 → 自动保存”中查看设置。默认每 3 分钟保存一次，新项目请先手动保存一次。\n\n卸载时再次打开本安装器，选择“卸载 / 恢复”。":@"Open Bambu Studio and choose File → AutoSave. The default interval is 3 minutes. Save a new project manually once first.\n\nTo remove the extension, open this installer again and choose Uninstall / Restore.",
        @"恢复完成":@"Restore complete",
        @"扩展已卸载。若官方已更新媒体组件，现有官方组件保持原样。恢复备份与间隔设置已保留。":@"The extension has been removed. If the official media component was updated, that newer component has been preserved. Recovery archives and interval settings have been retained.",
        @"插件已安装，但语言设置未保存":@"Installed, but the language preference was not saved",
        @"请检查插件目录的写入权限，然后在插件的“语言 / Language”菜单中选择语言。":@"Check write access to the plugin directory, then choose your language from the extension's Language menu.",
        @"读取安装文件失败。":@"Could not read the installation file.",
        @"无法确认安装文件已经写入。":@"Could not confirm that the installation file was written.",
        @"无法完整写入安装文件。":@"Could not completely write the installation file.",
        @"安装记录不是普通文件，已停止操作。":@"The installation record is not a regular file. The operation was stopped.",
        @"安装记录已损坏，现有组件保持原样。请保留备份以便恢复。":@"The installation record is damaged. Existing components were preserved. Keep the backups for recovery.",
        @"找不到有效的拓竹插件目录。":@"A valid Bambu Studio plugin directory could not be found.",
        @"另一个安装操作正在进行，或安装锁不可写。":@"Another installation is in progress, or the installation lock cannot be written.",
        @"插件文件缺失或不是普通文件，已停止操作。":@"A plugin file is missing or is not a regular file. The operation was stopped.",
        @"无法读取安装文件，现有组件保持原样。":@"The installation file could not be read. Existing components were preserved.",
        @"原媒体组件未通过拓竹官方签名校验，已停止安装。":@"The original media component failed official Bambu signature validation. Installation was stopped.",
        @"原组件备份与安装记录不一致，已停止操作。":@"The original-component backup does not match the installation record. The operation was stopped.",
        @"发现来源不明的同名备份，请先检查，现有文件保持原样。":@"An unrecognized backup with the same name was found. Check it first; existing files were preserved.",
        @"备份目录无效，已停止安装。":@"The backup directory is invalid. Installation was stopped.",
        @"归档备份已损坏，已停止安装。":@"The archived backup is damaged. Installation was stopped.",
        @"原组件备份校验失败。":@"Original-component backup verification failed.",
        @"安装结果校验失败；原组件备份已保留。":@"Installation verification failed. The original-component backup has been retained.",
        @"发现不完整且无法确认的安装状态，现有文件及备份保持原样。":@"The incomplete installation state could not be verified. Existing files and backups were preserved.",
        @"现有媒体组件缺失或类型不正确，已停止操作。":@"The current media component is missing or has the wrong file type. The operation was stopped.",
        @"原组件备份损坏，已停止恢复；现有文件保持原样。":@"The original-component backup is damaged. Restore was stopped and existing files were preserved.",
        @"恢复校验失败，备份已保留。":@"Restore verification failed. Backups have been retained.",
        @"媒体组件已被其他程序修改，已停止恢复。":@"The media component was changed by another program. Restore was stopped."
    };});
    // Older extensions can still supply the original localization keys.
    if (!english[key] && [key containsString:@"工程"]) {
        NSString *updated = [key stringByReplacingOccurrencesOfString:@"工程" withString:@"项目"];
        if (english[updated]) key = updated;
    }
    return [BSCurrentUILanguage() isEqual:@"zh-CN"] ? key : (english[key] ?: key);
}
NSString *BSFriendlyError(NSError *error) {
    if ([error.domain isEqual:@"BambuAutosave"] || [error.domain isEqual:@"BSAutoSaveSettings"]) return error.localizedDescription;
    return BSL(@"请检查插件目录是否存在、磁盘空间和写入权限。");
}

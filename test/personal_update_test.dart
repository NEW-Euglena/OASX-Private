import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:oasx/api/github_release_model.dart';
import 'package:oasx/config/constants.dart';
import 'package:oasx/modules/server/models/deploy_git_config.dart';
import 'package:oasx/service/app_update/app_version_utils.dart';
import 'package:oasx/service/app_update/installers/windows_update_installer.dart';

void main() {
  test('个人仓库的 Windows 正式包能被更新器选中，当前版本不会重复更新', () async {
    expect(
      updateUrlGithub,
      'https://api.github.com/repos/NEW-Euglena/OASX-Private/releases/latest',
    );
    expect(oasxRelease, 'https://github.com/NEW-Euglena/OASX-Private/releases');
    final release = GithubReleaseModel.fromJson({
      'tag_name': 'v0.3.6',
      'html_url': '$oasxRelease/tag/v0.3.6',
      'assets': [
        {'name': 'source.zip'},
        {
          'name': 'oasx_v0.3.6_windows.zip',
          'browser_download_url':
              '$oasxRelease/download/v0.3.6/oasx_v0.3.6_windows.zip',
        },
      ],
    });
    expect(release.isValid, isTrue);
    expect(AppVersionUtils.compareVersion('v0.3.5', release.version!), isTrue);
    expect(AppVersionUtils.compareVersion('v0.3.6', release.version!), isFalse);
    final asset = await const WindowsUpdateInstaller().selectAsset(release);
    expect(asset?.name, 'oasx_v0.3.6_windows.zip');
    expect(asset?.downloadUrl, startsWith('$oasxRelease/download/'));
  });

  test('部署配置缺省时使用个人后端，用户显式设置仍然优先', () {
    final tmp = Directory.systemTemp.createTempSync('oasx-deploy-read-');
    final file = File('${tmp.path}\\config\\deploy.yaml')
      ..createSync(recursive: true);
    addTearDown(() => tmp.deleteSync(recursive: true));
    file.writeAsStringSync('Deploy:\n  Git:\n    AutoUpdate: true\n');
    final defaults = DeployGitConfig.read(tmp.path);
    expect(
      defaults.repository,
      'https://github.com/NEW-Euglena/OAS-Private.git',
    );
    expect(defaults.branch, 'mine');
    file.writeAsStringSync(
      'Deploy:\n  Git:\n    AutoUpdate: false\n    Repository: https://example.test/other.git\n    Branch: custom\n',
    );
    final custom = DeployGitConfig.read(tmp.path);
    expect(custom.repository, 'https://example.test/other.git');
    expect(custom.branch, 'custom');
    expect(custom.autoUpdate, isFalse);
  }, skip: !Platform.isWindows);
}

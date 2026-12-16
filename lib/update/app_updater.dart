/// Updates the app itself from the GitHub Releases that the release
/// workflow publishes (tags like v0.1.0-build.12).
///
/// - Linux: downloads the tar.gz, unpacks it next to the app folder, swaps
///   the folders and restarts.
/// - Windows: downloads the zip, unpacks it next to the app folder, and a
///   small script swaps the folders once the app has closed, then restarts.
/// - Android: downloads the APK in the browser, where Android offers to
///   install it.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:archive/archive_io.dart';
import 'package:path/path.dart' as p;
import 'package:url_launcher/url_launcher.dart';

const updateRepoOwner = 'SjoerdPennings';
const updateRepoName = 'FifthSheetTools';

/// Set by the release workflow (`--dart-define=FST_BUILD=<run number>`).
/// Builds made by hand have 0 and never update themselves.
const currentBuild = int.fromEnvironment('FST_BUILD');

class AppRelease {
  final String tag;
  final String name;
  final int build;
  final String pageUrl;
  final Map<String, String> assets; // file name -> download url
  AppRelease(this.tag, this.name, this.build, this.pageUrl, this.assets);

  String? get assetForThisPlatform {
    if (Platform.isLinux) return assets['FifthSheetTools-linux-x64.tar.gz'];
    if (Platform.isWindows) return assets['FifthSheetTools-windows-x64.zip'];
    if (Platform.isAndroid) return assets['FifthSheetTools-android.apk'];
    return null;
  }
}

class UpdateException implements Exception {
  final String message;
  UpdateException(this.message);
  @override
  String toString() => message;
}

class AppUpdater {
  /// Whether this build can update itself at all.
  static bool get supported => currentBuild > 0 && (Platform.isLinux || Platform.isWindows || Platform.isAndroid);

  static int buildOf(String tag) => int.tryParse(RegExp(r'build\.(\d+)').firstMatch(tag)?[1] ?? '') ?? 0;

  /// The newest release, or null if it is not newer than this build.
  static Future<AppRelease?> checkForUpdate() async {
    final http = HttpClient()..userAgent = 'FifthSheetTools-updater';
    try {
      final req = await http.getUrl(
        Uri.https('api.github.com', '/repos/$updateRepoOwner/$updateRepoName/releases/latest'),
      );
      req.headers.set('Accept', 'application/vnd.github+json');
      final res = await req.close();
      final body = await res.transform(utf8.decoder).join();
      if (res.statusCode == 404) {
        throw UpdateException('No public releases found on GitHub (is the repository private?).');
      }
      if (res.statusCode != 200) throw UpdateException('GitHub answered ${res.statusCode}.');
      final j = jsonDecode(body) as Map;
      final tag = j['tag_name'].toString();
      final release = AppRelease(tag, j['name']?.toString() ?? tag, buildOf(tag), j['html_url'].toString(), {
        for (final a in (j['assets'] as List? ?? const []).whereType<Map>())
          a['name'].toString(): a['browser_download_url'].toString(),
      });
      return release.build > currentBuild ? release : null;
    } on SocketException catch (e) {
      throw UpdateException('Could not reach GitHub: ${e.message}');
    } finally {
      http.close();
    }
  }

  /// Downloads and installs [release]. On desktop this ends by restarting
  /// the app; on Android it hands the APK to the browser.
  static Future<void> install(AppRelease release, {void Function(String)? onStatus}) async {
    final url = release.assetForThisPlatform;
    if (url == null) throw UpdateException('The release has no download for this platform.');
    if (Platform.isAndroid) {
      // Android installs APKs itself once downloaded.
      if (!await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication)) {
        throw UpdateException('Could not open the download.');
      }
      return;
    }

    final appDir = File(Platform.resolvedExecutable).parent;
    final parent = appDir.parent;
    final staging = Directory(p.join(parent.path, '${p.basename(appDir.path)}.update'));
    try {
      final probe = File(p.join(parent.path, '.fst-write-test'));
      await probe.writeAsString('');
      await probe.delete();
    } catch (_) {
      throw UpdateException('The app folder (${appDir.path}) is not writable, so it cannot update itself.');
    }

    // Download.
    final archive = File(p.join(Directory.systemTemp.path, p.basename(Uri.parse(url).path)));
    onStatus?.call('Downloading ${release.name}…');
    final http = HttpClient()..userAgent = 'FifthSheetTools-updater';
    try {
      final res = await (await http.getUrl(Uri.parse(url))).close();
      if (res.statusCode != 200) throw UpdateException('Download failed (${res.statusCode}).');
      await res.pipe(archive.openWrite());
    } finally {
      http.close();
    }

    // Unpack next to the app.
    onStatus?.call('Unpacking…');
    if (await staging.exists()) await staging.delete(recursive: true);
    await _unpackInBackground(archive.path, staging.path);
    await archive.delete();
    // The Linux archive holds a FifthSheetTools/ folder; the Windows zip holds the files directly.
    final inner = Directory(p.join(staging.path, 'FifthSheetTools'));
    final newDir = await inner.exists() ? inner : staging;
    final exeName = p.basename(Platform.resolvedExecutable);
    if (!await File(p.join(newDir.path, exeName)).exists()) {
      throw UpdateException('The download does not contain $exeName.');
    }

    onStatus?.call('Restarting…');
    if (Platform.isLinux) {
      // Running programs can be moved on Linux, so swap the folders now.
      final old = Directory('${appDir.path}.old');
      if (await old.exists()) await old.delete(recursive: true);
      await appDir.rename(old.path);
      await newDir.rename(appDir.path);
      if (await staging.exists()) await staging.delete(recursive: true);
      await Process.start(p.join(appDir.path, exeName), const [], mode: ProcessStartMode.detached);
      await old.delete(recursive: true);
      exit(0);
    }

    // Windows locks running files: let a script swap the folders after we exit.
    final script = File(p.join(Directory.systemTemp.path, 'fst-update.cmd'));
    await script.writeAsString(
      [
        '@echo off',
        ':wait',
        'tasklist /FI "PID eq $pid" | find "$pid" >nul && (timeout /t 1 >nul & goto wait)',
        'robocopy "${newDir.path}" "${appDir.path}" /E /MIR /NFL /NDL /NJH /NJS >nul',
        'rmdir /S /Q "${staging.path}"',
        'start "" "${p.join(appDir.path, exeName)}"',
        'del "%~f0"',
      ].join('\r\n'),
    );
    await Process.start('cmd', ['/c', script.path], mode: ProcessStartMode.detached);
    exit(0);
  }

  static Future<void> _unpackInBackground(String archivePath, String dest) =>
      Isolate.run(() => unpack(archivePath, dest));

  static void unpack(String archivePath, String dest) {
    final input = InputFileStream(archivePath);
    try {
      final Archive archive = archivePath.endsWith('.zip')
          ? ZipDecoder().decodeStream(input)
          : TarDecoder().decodeBytes(GZipDecoder().decodeBytes(input.toUint8List()));
      final root = p.normalize(p.absolute(dest));
      for (final f in archive.files) {
        final target = p.normalize(p.join(root, f.name));
        if (!p.isWithin(root, target)) continue;
        if (f.isFile) {
          Directory(p.dirname(target)).createSync(recursive: true);
          final out = OutputFileStream(target);
          f.writeContent(out);
          out.closeSync();
          // Keep the executable bit (tar stores the mode).
          if (!Platform.isWindows && (f.mode & 0x49) != 0) Process.runSync('chmod', ['+x', target]);
        } else {
          Directory(target).createSync(recursive: true);
        }
      }
    } finally {
      input.closeSync();
    }
  }
}

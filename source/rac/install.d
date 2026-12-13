module rac.install;
import std.file : isDir, readText, remove, exists, mkdirRecurse;
import std.datetime.stopwatch : StopWatch, AutoStart;
import std.string : fromStringz, toStringz, indexOf;
import std.digest.sha : sha256Of;
import std.digest : toHexString;
import std.net.curl : download;
import std.algorithm : canFind;
import std.stdio : File;
import std.uni : sicmp;
import std.conv : to;
import rac.database;
import rac.formats;
import libarchive;
import d2sqlite3;
import std.json;
import rac;

/// This module contains functions related to installing packages.

/// Get the content from the current file. I got no idea what am i doing
bool pumpEntry(archive* a, scope bool delegate(ubyte[]) sink, LogFunctions loggers) {
  ubyte[4096] buf;
  while (true) {
    auto n = archive_read_data(a, buf.ptr, buf.length);
    if (n < 0) {
      auto error = archive_error_string(a);
      loggers.error(error is null ? "Unable to read archive entry" : error.fromStringz.idup);
      return false;
    }
    if (n == 0) return true;
    if (!sink(buf[0 .. cast(size_t) n])) return false;
  }
}

/** 
 * check checksum of a file
 * 
 * Params:
 *   file = file to check
 *   expectedChecksum = return true if this and the returned checksum are the same
 */
bool checksumCorrect(string file, string expectedChecksum) {
  auto hash = sha256Of(File(file, "rb").byChunk(64 * 1024));
  auto hex = toHexString(hash);
  return sicmp(hex[], expectedChecksum) == 0;
}

/**
 * Install a package from a local file.
 *
 * Params:
 *   path = archive to use
 *   loggers = user-defined loggers. more info in the main rac module
 *   root = root directory of the current system.
 *   update = wheter to update (already installed package)
 *   expectedPackageName = for installing from remote or updating
 *
 * Notes:
 *   Uses plain libarchive with no binding, see module libarchive.
 *   Because of this you must link your program with libarchive,
 *   for example, if you use Dub with the JSON format:
 *   ---
 *   "libs": ["archive"]
 *   ---
 *   Or, for SDLang:
 *   ---
 *   libs "archive"
 *   ---
 *
 * Returns:
 *   Unix exit code (for example 13, 1, 0). Errors are reported using the provided
 *   loggers; the return code is mostly for cli tools
 */
int installPackageFromFile(
  string path,
  LogFunctions loggers,
  Database db,
  string root = "/",
  bool update = false,
  string expectedPackageName = "",
  string cacheDir = "/var/cache/car",
  string expectedPackageVersion = ""
) {
  auto installTimer = StopWatch(AutoStart.yes);

  PackageInfo pkg;
  bool foundManifest = false;
  string manifest;
  string[] files;
  bool reinstall = false;

  auto a = archive_read_new();
  if (a is null) {
    loggers.error("Unable to initialize archive reader");
    return 1;
  }
  scope(exit) archive_read_free(a);
  archive_read_support_filter_all(a);
  archive_read_support_format_all(a);
  if (archive_read_open_filename(a, path.toStringz, 10_240) != ARCHIVE_OK) {
    auto error = archive_error_string(a);
    loggers.error(error is null ? "Unable to open archive" : error.fromStringz.idup);
    return 1;
  }

  auto disk = archive_write_disk_new();
  if (disk is null) {
    loggers.error("Unable to initialize archive writer");
    return 1;
  }
  scope(exit) archive_write_free(disk);
  archive_write_disk_set_options(disk, ARCHIVE_EXTRACT_TIME | ARCHIVE_EXTRACT_PERM |
    ARCHIVE_EXTRACT_UNLINK | ARCHIVE_EXTRACT_SECURE_NODOTDOT);

  archive_entry* e;
  int status;
  while ((status = archive_read_next_header(a, &e)) == ARCHIVE_OK) {
    auto pathname = archive_entry_pathname(e);
    if (pathname is null) {
      loggers.error("Archive entry has no pathname");
      return 1;
    }
    string name = pathname.fromStringz.idup;

    auto separator = name.indexOf('/');
    name = separator < 0 ? "" : name[separator + 1 .. $];
    if (name == "") {
      continue;
    } else if (name == "car.json") {
      foundManifest = true;
      if (!pumpEntry(a, (d) { manifest ~= cast(string) d.idup; return true; }, loggers)) return 1;
      continue;
    } else {
      files ~= name;
    }

    archive_entry_set_pathname(e, (root ~ name).toStringz);

    auto hard = archive_entry_hardlink(e);
    if (hard !is null) {
      string target = hard.fromStringz.idup;
      auto targetSeparator = target.indexOf('/');
      if (targetSeparator < 0) {
        loggers.error("Archive hard link has an invalid target");
        return 1;
      }
      target = target[targetSeparator + 1 .. $];
      archive_entry_set_hardlink(e, (root ~ target).toStringz);
    }

    if (archive_write_header(disk, e) != ARCHIVE_OK) {
      auto error = archive_error_string(disk);
      loggers.error(error is null ? "Unable to write archive header" : error.fromStringz.idup);
      return 1;
    }

    if (!pumpEntry(a, (d) {
      size_t written = 0;
      while (written < d.length) {
        auto n = archive_write_data(disk, d.ptr + written, d.length - written);
        if (n <= 0) {
          auto error = archive_error_string(disk);
          loggers.error(error is null ? "Unable to write archive entry" : error.fromStringz.idup);
          return false;
        }
        written += cast(size_t) n;
      }
      return true;
    }, loggers)) return 1;
  }

  if (status != ARCHIVE_EOF) {
    auto error = archive_error_string(a);
    loggers.error(error is null ? "Unable to read archive header" : error.fromStringz.idup);
    return 1;
  }

  if (!foundManifest) {
    loggers.error("Did not find /car.json in the package.");
    return 1;
  }

  pkg = new PackageInfo(parseJSON(manifest), files, db, loggers);

  if (db.packageAlreadyInstalled(pkg.packageName) && !update) {
    loggers.warn(pkg.packageName ~ " was already installed");
    reinstall = true;
    db.deletePackageRecord(pkg.packageName);
  }

  if (update) {
    auto oldFiles = db.packageFilesList(expectedPackageName);
    db.deletePackageRecord(expectedPackageName);

    foreach (file; oldFiles) {
      if (!files.canFind(file)) {
        auto fullPath = root ~ (file.length > 0 && file[0] == '/' ? file : "/" ~ file);
        if (exists(fullPath) && !fullPath.isDir()) {
          remove(fullPath);
        }
      }
    }
  }

  foreach (dep; pkg.deps) {
    if (dep.resolutionStatus == DependencyResolution.NotInstalled) {
      if (installRemotePackage(dep.packageName, loggers, db, cacheDir, root, false) != 0) {
        loggers.error("Failed to install dependency " ~ dep.packageName);
        return 1;
      }
    } else if (dep.resolutionStatus == DependencyResolution.InstalledWrongVersion) {
      loggers.error(
        dep.packageName ~ " is installed, but does not satisfy " ~
        dep.versionRange.toString());
      return 1;
    }
  }

  pkg.writeRecords();

  if (update && expectedPackageName != "" && expectedPackageVersion != "") {
    db.execute(
      "UPDATE installed_packages SET version = (?) WHERE name = (?)",
      expectedPackageVersion,
      expectedPackageName
    );
  }

  installTimer.stop();
  auto t = (installTimer.peek.total!"usecs" + 50) / 100;
  loggers.ok(
    update ? "Updated " : (reinstall ? "Reinstalled " : "Installed ") ~ pkg.packageName ~ " successfully in " ~
    to!string(t / 10) ~ "." ~ to!string(t % 10) ~ "ms"
  );
  return 0;
}

/** 
 * Download and cache a package.
 *
 * Params:
 *   name = package to cache
 *   loggers = loggers functions
 *   db = car installs db
 *   cacheDir = car cache dir
 *   root = system root dir
 *
 * Returns: success bool
 */
bool cachePackage(
  string name,
  LogFunctions loggers,
  Database db,
  string cacheDir,
  string root = "/"
) {
  auto pkg = db.getPackage(name);

  // this should never be triggered!
  // do not write code that uses this as an excuse to not
  // checking before running
  if (isCached(name, pkg.ver, cacheDir, root)) {
    loggers.warn("Package is already cached, skipping");
    return true;
  }

  loggers.info("Downloading " ~ pkg.url);

  // packages are stored in this way:
  // {cache dir}/{package name}/{package version}.car.tar.zst
  string fileDir = root ~ "/" ~ cacheDir ~ "/" ~ pkg.pkg;
  mkdirRecurse(fileDir);
  string filePath = fileDir ~ "/" ~ pkg.ver ~ ".car.tar.zst";

  download(pkg.url, filePath);

  // FIXME: maybe add the same to actuall insallation??
  if (!checksumCorrect(filePath, pkg.checksum)) {
    loggers.error("The checksum from the packagelist does not match.");
    return false;
  }

  return true;
}

/** 
 * Check if a package's specific version is cached.
 * 
 * Params:
 *   pkg = package to check
 *   ver = version to check
 *   cacheDir = car cache dir
 *   root = system root dir
 */
bool isCached(
  string pkg, 
  string ver,
  string cacheDir,
  string root = "/"
) {
  return exists(root ~ "/" ~ cacheDir ~ "/" ~ pkg ~ "/" ~ ver ~ ".car.tar.zst");
}

/** 
 * Cache and install a remote package by name.
 * 
 * Params:
 *   name = package to install
 *   loggers = logging funcs
 *   db = car installs db
 *   cacheDir = car cache dir
 *   root = sytsem root dir
 *   update = set to true for running updates
 */
int installRemotePackage(
  string name,
  LogFunctions loggers,
  Database db,
  string cacheDir = "/var/cache/car",
  string root = "/",
  bool update = false
) {
  auto pkg = db.getPackage(name);
  string ver = pkg.ver;

  if (!isCached(pkg.pkg, ver, cacheDir, root)) {
    if (!cachePackage(name, loggers, db, cacheDir, root)) return 1;
  }

  string file = root ~ "/" ~ cacheDir ~ "/" ~ pkg.pkg ~ "/" ~ ver ~ ".car.tar.zst";
  return installPackageFromFile(file, loggers, db, root, update, name, cacheDir, ver);
}

/**
 * Delete an installed package.
 *
 * Params:
 *   name = package to delete
 *   loggers = log funcs to use
 *   db = car installs db
 *   root = root dir of the system to install to
 */
int deleteInstalledPackage(
  string name,
  LogFunctions loggers,
  Database db,
  string root = "/",
) {
  auto deleteTimer = StopWatch(AutoStart.yes);

  if (!db.packageAlreadyInstalled(name)) {
    loggers.error(name ~ " is not installed");
    return 1;
  }

  auto files = db.packageFilesList(name);
  db.deletePackageRecord(name);
  foreach (file; files) {
    file = root ~ (file.length > 0 && file[0] == '/' ? file : "/" ~ file);
    try {
      if (!file.isDir()) file.remove();
    } catch (Exception e) {
      loggers.error("Error deleting package: " ~ e.msg);
      return 1;
    }
  }

  deleteTimer.stop();
  auto t = (deleteTimer.peek.total!"usecs" + 50) / 100;
  loggers.ok(
    "Deleted " ~ name ~ " successfully in " ~
    to!string(t / 10) ~ "." ~ to!string(t % 10) ~ "ms"
  );

  return 0;
}

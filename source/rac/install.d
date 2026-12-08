module rac.install;
import rac;
import rac.formats;
import libarchive;
import std.json;
import std.file : isDir, readText, remove;
import std.string : fromStringz, toStringz, indexOf;
import std.datetime.stopwatch : StopWatch, AutoStart;
import std.conv : to;
import d2sqlite3;
import std.algorithm : canFind;
import rac.database;

/// This module contains functions related to installing packages.

/// Get the content from the current file. I got no idea what am i doing
bool pumpEntry(archive* a, scope bool delegate(ubyte[]) sink, LogFunctions loggers) {
  ubyte[4096] buf;
  while (true) {
    auto n = archive_read_data(a, buf.ptr, buf.length);
    if (n < 0) {
      loggers.error(archive_error_string(a).fromStringz.idup);
      return false;
    }
    if (n == 0) return true;
    if (!sink(buf[0 .. n])) return false;
  }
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
  string expectedPackageName = ""
) {
  auto installTimer = StopWatch(AutoStart.yes);

  PackageInfo pkg;
  bool foundManifest = false;
  string manifest;
  string[] files;
  bool reinstall = false;

  auto a = archive_read_new();
  scope(exit) archive_read_free(a);
  archive_read_support_filter_all(a);
  archive_read_support_format_all(a);
  if (archive_read_open_filename(a, path.toStringz, 10_240) != ARCHIVE_OK) {
    loggers.error(archive_error_string(a).fromStringz.idup);
    return 1;
  }

  auto disk = archive_write_disk_new();
  scope(exit) archive_write_free(disk);
  archive_write_disk_set_options(disk, ARCHIVE_EXTRACT_TIME | ARCHIVE_EXTRACT_PERM |
    ARCHIVE_EXTRACT_UNLINK | ARCHIVE_EXTRACT_SECURE_NODOTDOT);

  archive_entry* e;
  int status;
  while ((status = archive_read_next_header(a, &e)) == ARCHIVE_OK) {
    string name = archive_entry_pathname(e).fromStringz.idup;

    name = name.indexOf('/') < 0 ? "" : name[name.indexOf('/') + 1 .. $];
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
      target = target[target.indexOf('/') + 1 .. $];
      archive_entry_set_hardlink(e, (root ~ target).toStringz);
    }

    if (archive_write_header(disk, e) != ARCHIVE_OK) {
      loggers.error(archive_error_string(disk).fromStringz.idup);
      return 1;
    }

    if (!pumpEntry(a, (d) {
      if (archive_write_data(disk, d.ptr, d.length) < 0) {
        loggers.error(archive_error_string(disk).fromStringz.idup);
        return false;
      }
      return true;
    }, loggers)) return 1;
  }

  if (status != ARCHIVE_EOF) {
    loggers.error(archive_error_string(a).fromStringz.idup);
    return 1;
  }

  if (!foundManifest) {
    loggers.error("Did not find /car.json in the package.");
    return 1;
  }

  pkg = new PackageInfo(parseJSON(manifest), files, db);

  if (db.packageAlreadyInstalled(pkg.packageName) && !update) {
    loggers.warn(pkg.packageName ~ " was already installed");
    reinstall = true;
    db.deletePackageRecord(pkg.packageName);
  }

  if (update) {
    db.deletePackageRecord(expectedPackageName);

    foreach (file; db.packageFilesList(expectedPackageName)) {
      if (!files.canFind(file)) {
        remove(file);
      }
    }
  }

  string[] extraRemoteInstalls;
  foreach (dep; pkg.deps) {
    if (dep.resolutionStatus == DependencyResolution.NotInstalled) {
      extraRemoteInstalls ~= dep.packageName;
    } else if (dep.resolutionStatus == DependencyResolution.InstalledWrongVersion) {
      loggers.error(
        dep.packageName ~ " is installed, but does not satisfy " ~
        dep.versionRange.toString());
      return 1;
    }
  }

  pkg.writeRecords();

  installTimer.stop();
  auto t = (installTimer.peek.total!"usecs" + 50) / 100;
  loggers.ok(
    update ? "Updated " : (reinstall ? "Reinstalled " : "Installed ") ~ pkg.packageName ~ " successfully in " ~
    to!string(t / 10) ~ "." ~ to!string(t % 10) ~ "ms"
  );
  return 0;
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
    file = "/" ~ file;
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

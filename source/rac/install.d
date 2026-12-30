module rac.install;
import std.file : copy, dirEntries, exists, isDir, mkdirRecurse, 
       readText, remove, rename, rmdirRecurse, SpanMode, write,
       getAttributes, setAttributes;
import std.string : fromStringz, indexOf, split, splitLines, 
       strip, toLower, toStringz;
import std.path : absolutePath, baseName, 
       buildPath, relativePath, stripExtension;
import std.algorithm : canFind, findSplit, startsWith;
import std.datetime.stopwatch : AutoStart, StopWatch;
import std.exception : collectException, enforce;
import std.regex : matchFirst, regex;
import std.process : Config, execute;
import std.digest.sha : sha256Of;
import std.digest : toHexString;
import std.net.curl : download;
import std.conv : to, octal;
import std.stdio : File;
import std.uni : sicmp;
import rac.database;
import rac.formats;
import libarchive;
import std.array;
import d2sqlite3;
import std.json;
import rac;

string rootedPath(string root, string path) {
  while (path.length > 0 && path[0] == '/') path = path[1 .. $];
  while (root.length > 1 && root[$ - 1] == '/') root = root[0 .. $ - 1];
  if (root == "") return "/" ~ path;
  if (root == "/") return "/" ~ path;
  return root ~ "/" ~ path;
}

string cacheDirectoryPath(string root, string path) {
  if (path.length > 0 && path[0] != '/') return absolutePath(path);
  return rootedPath(root, path);
}

/// This module contains functions related to installing packages.

/// Get the content from the current file. I got no idea what am i doing
bool pumpEntry(archive* a, scope bool delegate(ubyte[]) sink, ref LogFunctions loggers) {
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
 * Convert a .PKGINFO into a car.json manifest.
 * 
 * Params:
 *   pkgInfo = content of the .PKGINFO file
 */
JSONValue pkgInfoToCarJson(string pkgInfo) {
  JSONValue json = parseJSON("{}");

  // i feel super smart after writing this thingy myself
  immutable string[string] vals = [
    "pkgname": "package",
    "pkgver": "version",
    "license": "license"
  ]; 

  string[string] depend;
  
  foreach (line; pkgInfo.splitLines()) {
    line = line.strip;
    if (line == "" || line[0] == '#') continue;

    auto parts = line.findSplit("=");
    auto key = parts[0].strip;
    auto value = parts[2].strip;

    if (key == "depend") {
      auto m = value.matchFirst(regex(`^[^<>=]+`));
      if (!m.empty) depend[m.hit] = "*";
    } else if (auto field = key in vals) {
      json[*field] = value;
    }
  }

  json["dependencies"] = depend;

  return json;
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
  ref LogFunctions loggers,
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

  JSONValue manifestJson;
  bool isArch;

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

    if (name == ".PKGINFO") isArch = true;

    if (!isArch) {
      auto separator = name.indexOf('/');
      name = separator < 0 ? "" : name[separator + 1 .. $];
    }

    if (name == "") {
      continue;
    } else if (name == "car.json" || name == ".PKGINFO") {
      foundManifest = true;
      if (!pumpEntry(a, (d) { manifest ~= cast(string) d.idup; return true; }, loggers)) return 1;
      if (name == ".PKGINFO") {
        loggers.warn("Installing an Arch Linux package");
        manifestJson = pkgInfoToCarJson(manifest);
      } else {
        manifestJson = parseJSON(manifest);
      }
      continue;
    } else if (name[$ - 1] != '/') {
      files ~= name;
    }

    archive_entry_set_pathname(e, rootedPath(root, name).toStringz);

    auto hard = archive_entry_hardlink(e);
    if (hard !is null) {
      string target = hard.fromStringz.idup;
      auto targetSeparator = target.indexOf('/');
      if (targetSeparator < 0) {
        loggers.error("Archive hard link has an invalid target");
        return 1;
      }
      target = target[targetSeparator + 1 .. $];
      archive_entry_set_hardlink(e, rootedPath(root, target).toStringz);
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
    loggers.error("Archive " ~ path ~ " does not contain /car.json");
    return 1;
  }

  pkg = new PackageInfo(manifestJson, files, db, loggers);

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
        auto fullPath = rootedPath(root, file);
        if (exists(fullPath) && !fullPath.isDir()) {
          remove(fullPath);
        }
      }
    }
  }

  if (!pkg.writeRecords()) {
    loggers.error("Failed to install package");
    return 1;
  }

  if (update && expectedPackageName != "" && expectedPackageVersion != "") {
    db.execute(
      "UPDATE installed_packages SET version = (?) WHERE name = (?)",
      expectedPackageVersion,
      expectedPackageName
    );
  }

  installTimer.stop();

  // dependencies do not count in install timer (of course lmfao)
  foreach (dep; pkg.deps) {
    if (dep.resolutionStatus == DependencyResolution.NotInstalled) {
      if (installRemotePackage(dep.packageName, loggers, db, cacheDir, root, false) != 0) {
        loggers.error("Failed to install dependency " ~ dep.packageName);
        loggers.warn("Skipping failed install");
      }
    } else if (dep.resolutionStatus == DependencyResolution.InstalledWrongVersion) {
      loggers.error(
        dep.packageName ~ " is installed, but does not satisfy " ~
        dep.versionRangeString);
      return 1;
    }
  }

  auto t = (installTimer.peek.total!"usecs" + 50) / 100;
  loggers.ok(
    update ? "Updated " : (reinstall ? "Reinstalled " : "Installed ") ~ "\033[1m" ~
    pkg.packageName ~ "\033[0m(" ~ pkg.packageVersionString ~ ") successfully in " ~ 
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
int cachePackage(
  string name,
  ref LogFunctions loggers,
  Database db,
  string cacheDir,
  string root = "/"
) {
  auto pkg = db.getPackage(name);

  if (pkg.url == "") {
    loggers.error(name ~ " is not in the package list");
    return false;
  }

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
  string fileDir = cacheDirectoryPath(root, cacheDir) ~ "/" ~ pkg.pkg;
  mkdirRecurse(fileDir);
  string filePath = fileDir ~ "/" ~ pkg.ver ~ ".car.tar.zst";

  download(pkg.url, filePath);

  // FIXME: maybe add the same to actuall insallation??
  if (!checksumCorrect(filePath, pkg.checksum)) {
    loggers.error("The checksum from the packagelist does not match.");
    return 10;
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
  return exists(cacheDirectoryPath(root, cacheDir) ~ "/" ~ pkg ~ "/" ~ ver ~ ".car.tar.zst");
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
  ref LogFunctions loggers,
  Database db,
  string cacheDir = "/var/cache/car",
  string root = "/",
  bool update = false
) {
  auto pkg = db.getPackage(name);
  if (pkg.pkg == "" || pkg.url == "") {
    loggers.error(name ~ " is not available");
    return 1;
  }

  string ver = pkg.ver;

  if (!isCached(pkg.pkg, ver, cacheDir, root)) {
    int res = cachePackage(name, loggers, db, cacheDir, root);
    if (res != true) return res;
  }

  string file = cacheDirectoryPath(root, cacheDir) ~ "/" ~ pkg.pkg ~ "/" ~ ver ~ ".car.tar.zst";
  int result = installPackageFromFile(file, loggers, db, root, update, name, cacheDir, ver);
  if (result != 0 && exists(file)) {
    loggers.warn("Cached package " ~ name ~ " failed validation; retrying download");
    collectException(remove(file));
    if (!cachePackage(name, loggers, db, cacheDir, root)) return 1;
    result = installPackageFromFile(file, loggers, db, root, update, name, cacheDir, ver);
  }
  return result;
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
  ref LogFunctions loggers,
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
    file = rootedPath(root, file);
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

/** 
 * Convert a .deb package to .car.tar.zst. 
 *
 * The result is written to:
 * {root}/{cacheDir}/{.deb file name without ".deb"}.car.tar.zst
 *
 * Params:
 *   dotDebFile = .deb package to convert
 *   loggers = user-defined loggers
 *   root = system root dir
 *   cacheDir = car cache dir
 */
int convertFromDpkg(
  string dotDebFile, 
  ref LogFunctions loggers,
  string root = "/", 
  string cacheDir = "/var/cache/car"
) {
  try {
    string deb = absolutePath(dotDebFile);
    if (!exists(deb)) {
      loggers.error("No such file: " ~ deb);
      return 1;
    }
 
    string outDir = cacheDirectoryPath(root, cacheDir);
    string work = outDir ~ "/convert-deb.tmp";
    if (exists(work)) rmdirRecurse(work);
    mkdirRecurse(work);
    scope(exit) collectException(rmdirRecurse(work));
 
    auto members = execute(["ar", "t", deb]);
    if (members.status != 0) {
      loggers.error("ar failed: " ~ members.output.strip);
      return 1;
    }
 
    string controlTar, dataTar;
    foreach (member; members.output.splitLines) {
      foreach (ext; ["", ".gz", ".xz", ".zst", ".bz2", ".lzma"]) {
        if (member == "control.tar" ~ ext) controlTar = member;
        if (member == "data.tar" ~ ext) dataTar = member;
      }
    }
    if (controlTar == "" || dataTar == "") {
      loggers.error("Not a valid .deb package: " ~ deb);
      return 1;
    }
 
    auto unpack = execute(["ar", "x", deb, controlTar, dataTar],
      null, Config.none, size_t.max, work);
    if (unpack.status != 0) {
      loggers.error("ar failed: " ~ unpack.output.strip);
      return 1;
    }
 
    auto control = execute(["tar", "-xOf", buildPath(work, controlTar), "./control"]);
    if (control.status != 0) {
      control = execute(["tar", "-xOf", buildPath(work, controlTar), "control"]);
    }
    if (control.status != 0) {
      loggers.error("Unable to read the control file: " ~ control.output.strip);
      return 1;
    }
 
    string[string] fields;
    string key;
    foreach (line; control.output.splitLines) {
      if (line.startsWith(" ", "\t")) {
        if (key != "") fields[key] ~= "\n" ~ line.strip;
        continue;
      }
      auto parts = line.findSplit(":");
      if (parts[1] == "") continue;
      key = parts[0].toLower;
      fields[key] = parts[2].strip;
    }
 
    string name = fields.get("package", "");
    if (name.matchFirst(regex(`^[a-z0-9][a-z0-9+.-]+$`)).empty) {
      loggers.error("Missing or invalid package name");
      return 1;
    }
 
    string debVersion = fields.get("version", "");
    auto epoch = debVersion.findSplit(":");
    string upstream = epoch[1] == "" ? debVersion : epoch[2];
    auto v = upstream.matchFirst(regex(`^(\d+)(?:\.(\d+))?(?:\.(\d+))?`));
    if (v.empty) {
      loggers.error("Unable to parse version: " ~ debVersion);
      return 1;
    }
    string ver = to!string(to!ulong(v[1]))
      ~ "." ~ to!string(to!ulong(v[2].length ? v[2] : "0"))
      ~ "." ~ to!string(to!ulong(v[3].length ? v[3] : "0"))
      ~ "+deb";
 
    string[string] deps;
    foreach (group; fields.get("depends", "").split(",")) {
      auto m = group.findSplit("|")[0].strip
        .matchFirst(regex(`^[a-z0-9][a-z0-9+.-]*`));
      if (!m.empty) deps[m.hit] = ">=0.0.0";
    }
 
    JSONValue[] authors;
    auto maintainer = fields.get("maintainer", "")
      .matchFirst(regex(`^(.*?)\s*<([^>]*)>`));
    if (!maintainer.empty) {
      authors ~= JSONValue(["name": maintainer[1], "email": maintainer[2]]);
    }
 
    auto description = fields.get("description", "").splitLines;
    auto manifest = JSONValue([
      "package": JSONValue(name),
      "version": JSONValue(ver),
      "license": JSONValue("unknown"),
      "description": JSONValue(description.length ? description[0] : ""),
      "notes": JSONValue([
        "Converted from a .deb package",
        "Original Debian version: " ~ debVersion
      ]),
      "execute": JSONValue(string[].init),
      "authors": JSONValue(authors),
      "dependencies": JSONValue(deps)
    ]);
 
    string pkgDir = buildPath(work, "package");
    mkdirRecurse(pkgDir);
    auto extract = execute(["tar", "-xf", buildPath(work, dataTar), "-C", pkgDir]);
    if (extract.status != 0) {
      loggers.error("tar failed: " ~ extract.output.strip);
      return 1;
    }
 
    string list;
    foreach (entry; dirEntries(pkgDir, SpanMode.depth, false)) {
      if (entry.isSymlink || !entry.isDir) {
        string rel = relativePath(entry.name, work);
        if (rel == "package/car.json") {
          loggers.error("Package already contains /car.json");
          return 1;
        }
        list ~= rel ~ "\0";
      }
    }
    write(buildPath(pkgDir, "car.json"), manifest.toPrettyString());
    list ~= "package/car.json\0";
 
    string listFile = buildPath(work, "files.list");
    write(listFile, list);
 
    string outFile = outDir ~ "/" ~ deb.baseName.stripExtension ~ ".car.tar.zst";
 
    string partial = outFile ~ ".partial";
    scope(exit) if (exists(partial)) collectException(remove(partial));
    auto pack = execute(["tar", "-I", "zstd -T0", "-cf", partial, "-C", work,
      "--null", "--no-recursion", "-T", listFile]);
    if (pack.status != 0) {
      loggers.error("tar failed: " ~ pack.output.strip);
      return 1;
    }
    rename(partial, outFile);
 
    loggers.ok("Created " ~ outFile);
    return 0;
  } catch (Exception e) {
    loggers.error("Failed to convert " ~ dotDebFile ~ ": " ~ e.msg);
    return 1;
  }
}

int installAppImage(
  string dotAppImageFile, 
  ref LogFunctions loggers,
  string root = "/",
  Database db
) {
  string[] files;

  if (!exists(dotAppImageFile)) {
    loggers.error(dotAppImageFile ~ " does not exist.");
    return 2;
  }

  string nloc = root ~ "/usr/bin/" ~ baseName(dotAppImageFile);
  copy(dotAppImageFile, nloc);
  nloc.setAttributes(nloc.getAttributes | octal!700);

  files ~= nloc;

  auto getDesktopFile = execute([nloc, "--appimage-extract"]);
  if (getDesktopFile.status != 0) {
    loggers.error("Failed to get .desktop file.");
    return 1;
  }

  string desktopFile;
  foreach (entry; dirEntries("./squashfs-root/", "*.desktop", SpanMode.shallow, false)) {
    desktopFile = entry.name.absolutePath();
  }
  if (desktopFile.length == 0) {
    loggers.warn("No .desktop file!");
  } else {
    string desktopFileContent = readText(desktopFile);
    string newDesktopFileContent;

    bool execChanged;
    foreach (line; desktopFileContent.splitLines()) {
      string newLine = line;

      if (line.startsWith("Exec=")) {
        newLine = "Exec=" ~ absolutePath(nloc);
      }

      newDesktopFileContent ~= newLine ~ "\n";
    }

    string f = root ~ "/usr/share/applications/" ~ baseName(desktopFile);
    write(f, newDesktopFileContent);
    files ~= f;
  }

  rmdirRecurse("./squashfs-root/");

  string base = baseName(nloc.replace(".AppImage", "").replace(".appimage", ""));
  loggers.ok("Installed \033[1m" ~ dotAppImageFile ~ "\033[0m as " ~ base);
  auto pkg = new PackageInfo(files, db, base);
  db.addPackageRecord(pkg, loggers);

  return 0;
}

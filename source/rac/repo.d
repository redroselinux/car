module rac.repo;
import std.file : getcwd, chdir, write, dirEntries, SpanMode, copy, rmdirRecurse, exists, mkdir, readText;
import std.string : endsWith, startsWith, splitLines, replace, split, strip;
import std.stdio : writeln, readln;
import core.stdc.stdlib : exit;
import std.process : execute;
import std.net.curl : get;
import std.conv : to;
import rac.database;
import std.array;
import d2sqlite3;
import std.json;
import log;
import rac;

/**
 * A package in a repo.
 */
struct RepoNode {
  string pkg;
  string url;
  string ver;
  string license;
  string description;
  string checksum;
}

/**
 * Repository metadata.
 *
 * See_Also:
 *   pickRepositories
 */
struct RepoPickerNode {
  string url;
  bool official;
  string description;
  bool def;
  bool foss;
}

/**
 * Handle selection of repositories for both interactive and non-interactive settings.
 *
 * Params:
 *   db = database of car installs
 *   interactive = if false, never ask the user anything
 *   url = repos.json link or file path with offline set to true
 *   loggers = log funcs as always
 *   offline = use url as a file path
 */
string[] pickRepositories(
  Database db, 
  bool interactive, 
  string url,
  ref LogFunctions loggers,
  bool offline = false
) {
  JSONValue repos = offline ? parseJSON(readText(url)) : parseJSON(get(url));

  string[] selectedAdd;
  RepoPickerNode[] options;
  foreach (repo; repos.array) {
    RepoPickerNode p;
    p.url = repo["url"].get!string;
    p.description = repo["description"].get!string;
    p.official = repo["official"].get!bool;
    p.def = repo["default"].get!bool;
    if (p.def) selectedAdd ~= p.url;
    p.foss = repo["foss"].get!bool;
    options ~= p;
  }

  if (interactive) {
    string[] defaultIndexes;
    foreach (i, repo; options) {
      if (repo.def) defaultIndexes ~= to!string(i);
    }
    string def = defaultIndexes.join(" ");
    selectedAdd = [];

    foreach (i, repo; options) {
      string status = repo.official ? " \033[92m(official)\033[0m" : " \033[93m(community)\033[0m";
      status ~= !repo.foss ? " \033[91m(proprietary)\033[0m" : "";
      log.info(to!string(i) ~ ": " ~ repo.url ~ status);
    }

    do {
      try {
        string answer = loggers.ask("Choose options separated by spaces [" ~ def ~ "]");
        string trimmedAnswer = answer.strip();
        string[] h = trimmedAnswer.length == 0 ? def.split(" ") : trimmedAnswer.split();
        foreach (stringIndex; h) {
          int index = to!int(stringIndex);
          if (index < 0 || index >= options.length) continue;
          selectedAdd ~= options[index].url;
        }
      } catch (Exception e) continue;
      break;
    } while (true);
  }

  return selectedAdd;
}

/**
 * Generate a package list from a repo directory.
 *
 * Params:
 *   directory = generate from directory
 *   output = output packagelist file
 *   urlPrefix = url prefix to use in generation
 *   loggers = obvious
 *
 * History:
 *   Originally from https://github.com/redroselinux/car-repo-init.
 *   Edited to suit Car 4.x and the current code style.
 */
void generatePackageList(string directory, string output, string urlPrefix, ref LogFunctions loggers) {
  auto odir = getcwd(); chdir(directory);

  auto generated = parseJSON("[]");
  JSONValue[] packages;
  foreach (file; dirEntries(".", SpanMode.shallow)) {
    if (file.name.endsWith(".car.tar.zst")) {
      loggers.verbose("extracting " ~ file.name ~ " to /tmp/pkg");

      if (exists("/tmp/pkg")) rmdirRecurse("/tmp/pkg");
      mkdir("/tmp/pkg");
      scope (exit) {
        if (exists("/tmp/pkg")) rmdirRecurse("/tmp/pkg");
      }

      auto extract_proc = execute([
        "tar", "-I", "zstd", "-xf", file.name, "-C", "/tmp/pkg",
        "--strip-components=1"
      ]);
      if (extract_proc.status != 0) {
        writeln(extract_proc.output);
        loggers.error("failed to extract " ~ file.name);
        exit(extract_proc.status);
      }

      auto sha256 = execute(["sha256sum", file.name]).output.split(" ")[0];

      {
        int pkgEntryCount;
        bool hasOnlyCarDir;
        foreach (entry; dirEntries("/tmp/pkg", SpanMode.shallow)) {
          pkgEntryCount++;
          if (entry.name == "/tmp/pkg/car" && entry.isFile())
            hasOnlyCarDir = true;
        }

        if (pkgEntryCount == 1 && hasOnlyCarDir) {
          loggers.warn(file.name ~ " only contains /car file, skipping");
          rmdirRecurse("/tmp/pkg");
          continue;
        }
      }

      string tmpMeta = "/tmp/car_" ~ file.name.replace("/", "_") ~ ".json";
      try {
        copy("/tmp/pkg/car.json", tmpMeta);
        rmdirRecurse("/tmp/pkg");
      } catch (Exception e) {
        loggers.warn("no metadata file for " ~ file.name);
        continue;
      }
      auto metadata = readText(tmpMeta).parseJSON();

      bool worked = false;
      try {
        metadata["url"] = urlPrefix ~ "/" ~ file.name.replace("./", "");
        metadata["checksum"] = sha256;
      } catch (Exception e) {
        loggers.error("Failed to generate packagelist entry:" ~ e.msg);
      }

      packages ~= metadata;
    }
  }

  generated = JSONValue(packages);

  chdir(odir);

  output.write(generated.toPrettyString() ~ "\n");
  loggers.info("Wrote to " ~ output);
}

/** 
 * Parse a packagelist.
 * 
 * Params:
 *   list = packagelist parsed as json
 *
 * History:
 *   I wrote this while eating terrible food (made by me).
 */
RepoNode[] getPackagesFromPackagelist(JSONValue list, ref LogFunctions loggers) {
  RepoNode[] result;

  foreach (pkg; list.array) {
    RepoNode node;
    node.description = "";
    node.license = "";

    try {
      node.pkg = pkg["package"].get!string;
    } catch (Exception) {
      // yes, it is a reference.
      loggers.warn("Skipping package (No Name)");
      continue;
    }

    try {
      node.checksum = pkg["checksum"].get!string;
      node.url = pkg["url"].get!string;
      node.ver = pkg["version"].get!string;
    } catch (Exception) {
      loggers.warn("Broken package entry for " ~ node.pkg);
      continue;
    }

    try {
      node.description = pkg["description"].get!string;
      node.license = pkg["license"].get!string;
    } catch (Exception) { /* optional */ }

    result ~= node;
  }

  return result;
}

/** 
 * Update package lists
 *
 * Params:
 *   repos = repos to fetch from
 *   db = car installs database
 */
bool listup(string[] repos, Database db, ref LogFunctions loggers) {
  RepoNode[] packages;

  foreach (url; repos) {
    loggers.info("Updating " ~ url);

    auto packagelist = parseJSON(get(url));
    auto parsed = getPackagesFromPackagelist(packagelist, loggers);
    packages ~= parsed;
  }

  db.deleteTable("package_list");

  foreach (pkg; packages) {
    if (!db.writePackageToList(pkg)) {
      loggers.error("Failed to write package " ~ pkg.pkg ~ " to package_list");
      return false;
    }
  }

  return true;
}
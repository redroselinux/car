module rac.repo;
import std.file : getcwd, chdir, write, dirEntries, SpanMode, copy, rmdirRecurse, exists, mkdir, readText;
import std.stdio : writeln;
import std.string : endsWith, startsWith, splitLines, replace;
import std.process : execute;
import std.array;
import core.stdc.stdlib : exit;
import rac;
import std.json;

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
void generatePackageList(string directory, string output, string urlPrefix, LogFunctions loggers) {
  auto odir = getcwd(); chdir(directory);

  auto generated = parseJSON("[]");
  JSONValue[] packages;
  foreach (file; dirEntries(".", SpanMode.shallow)) {
    if (file.name.endsWith(".car.tar.zst")) {
      loggers.verbose("extracting " ~ file.name ~ " to /tmp/pkg");

      if (!exists("/tmp/pkg")) mkdir("/tmp/pkg");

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

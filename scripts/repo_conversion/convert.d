import std.process;
import std.string;
import std.array;
import std.stdio;
import std.json;
import std.path;
import std.file;

// this script is made for 100% correct arg usage; exceptions will be thrown if you violate
// this usage: rdmd convert.d old.tar.zst new.car.tar.zst
//
// dont judge i wrote this on midnight

JSONValue manifestConversion(string oldTypeManifest, string packageName) {
  writeln("- " ~ packageName);

  auto result = parseJSON("{}");
  result["package"] = baseName(packageName);

  auto deps = parseJSON("{}");
  string[] commands;

  foreach (line; oldTypeManifest.splitLines()) {
    line = line.strip();
    if (line == "") continue;

    auto parts = line.split(" ");

    if (parts[0] == "version" && parts.length > 1) {
      result["version"] = parts[1];
    } else if (parts[0] == "exec" && parts.length > 1) {
      commands ~= join(parts[1 .. $], " ");
    } else if (parts[0] == "dep" && parts.length > 1) {
      // Car 3.0 had no version range checks
      deps[parts[1]] = "*";
    } else {
      continue;
    }
  }

  result["dependencies"] = deps;
  result["execute"] = JSONValue(commands);

  return result;
}

void main(string[] args) {
  string from = args[1];
  string to = args[2];
  string name = args[1].replace(".tar.zst", "");

  if (exists("work")) rmdirRecurse("work");
  mkdir("work");
  auto p = execute(["tar", "xf", from, "-C", "work", "--strip-components=1"]);
  assert(p.status == 0, "tar ran succesfully");

  auto m = "work/car".readText();
  std.file.write("work/car.json", manifestConversion(m, name).toPrettyString());

  auto pp = execute(["tar", "-I", "zstd", "-cf", to, "work"]);
  assert(pp.status == 0, "tar ran succesfully");
}

module rac.install;
import libarchive;
import std.stdio;
import std.string : fromStringz, toStringz, indexOf;

int installPackageFromFile(string path, string root = "/") {
  auto a = archive_read_new();
  scope(exit) archive_read_free(a);
  archive_read_support_filter_all(a);
  archive_read_support_format_all(a);
  if (archive_read_open_filename(a, path.toStringz, 10240) != ARCHIVE_OK) {
    writeln(archive_error_string(a).fromStringz);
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
    if (name == "" || name == "car") {
      continue;
    }
    writeln(root ~ name);
    archive_entry_set_pathname(e, (root ~ name).toStringz);

    auto hard = archive_entry_hardlink(e);
    if (hard !is null) {
      string target = hard.fromStringz.idup;
      target = target[target.indexOf('/') + 1 .. $];
      archive_entry_set_hardlink(e, (root ~ target).toStringz);
    }

    if (archive_write_header(disk, e) != ARCHIVE_OK) {
      writeln(archive_error_string(disk).fromStringz);
      return 1;
    }
    ubyte[4096] buf;
    for (;;) {
      auto n = archive_read_data(a, buf.ptr, buf.length);
      if (n < 0) {
        writeln(archive_error_string(a).fromStringz);
        return 1;
      }
      if (n == 0) break;
      if (archive_write_data(disk, buf.ptr, n) < 0) {
        writeln(archive_error_string(disk).fromStringz);
        return 1;
      }
    }
    if (archive_write_finish_entry(disk) != ARCHIVE_OK) {
      writeln(archive_error_string(disk).fromStringz);
      return 1;
    }
  }

  if (status != ARCHIVE_EOF) {
    writeln(archive_error_string(a).fromStringz);
    return 1;
  }
  return 0;
}

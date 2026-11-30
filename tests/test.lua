local fail_all, fail_archives, fail_current = false, false, false
local current_unavailable = false
local archive_unavailable = false

local linux_downloads = [[
<option value="26.7">26.7.0</option>
<option value="9.7">9.7.2 LTS</option>
<option value="8.4">8.4.13.1 LTS</option>
(mysql-26.7.0-linux-glibc2.28-aarch64.tar.xz)
(mysql-26.7.0-linux-glibc2.28-x86_64-minimal.tar.xz)
(mysql-26.7.0-linux-glibc2.28-x86_64.tar.xz)
(mysql-test-8.4.13.1-linux-glibc2.28-x86_64.tar.xz)
(mysql-8.4.13.1-linux-glibc2.28-x86_64-minimal.tar.xz)
(mysql-8.4.13.1-linux-glibc2.28-x86_64.tar.xz)
]]

local macos_downloads = [[
<option value="26.7">26.7.0</option>
(mysql-26.7.0-macos15-x86_64.tar.gz)
(mysql-26.7.0-macos15-arm64.tar.gz)
(mysql-8.4.13.1-macos15-arm64.tar.gz)
]]

-- The archives page for a release MySQL has since replaced.
local linux_archive_8_4_13 = [[
(mysql-8.4.13-linux-glibc2.28-x86_64-minimal.tar.xz)
(mysql-8.4.13-linux-glibc2.28-x86_64.tar.xz)
]]

local macos_archive_8_4_13 = [[
(mysql-8.4.13-macos15-arm64.tar.gz)
]]

local archive_records = {
  {
    flavor = "mysql",
    minimal = false,
    OS = "Linux",
    arch = "amd64",
    version = "8.0.33",
    url = "https://dev.mysql.com/get/Downloads/MySQL-8.0/mysql-8.0.33-linux.tar.gz",
    checksum = "SHA512:archive-checksum",
  },
}

package.preload.http = function()
  return {
    -- http.get yields on the network and cannot run under pcall in Lua 5.1.
    get = function()
      error("http.get must not be used; use http.try_get")
    end,
    try_get = function(request)
      if fail_all or (fail_archives and request.url:find("datacharmer", 1, true)) then
        return nil, "network error"
      end
      if fail_current and not request.url:find("datacharmer", 1, true) then
        return nil, "network error"
      end
      if request.url:find("datacharmer", 1, true) then
        if archive_unavailable then
          return { status_code = 503, body = "unavailable" }
        end
        return { status_code = 200, body = "archive fixture" }
      end
      if current_unavailable then
        return { status_code = 503, body = "unavailable" }
      end
      local macos = request.url:find("os=33", 1, true)
      if request.url:find("/archives/community/", 1, true) and request.url:find("version=8.4.13&", 1, true) then
        return { status_code = 200, body = macos and macos_archive_8_4_13 or linux_archive_8_4_13 }
      end
      -- Any other page, including the archives page for a version it does not
      -- have, shows the newest release, like the real site.
      if macos then
        return { status_code = 200, body = macos_downloads }
      end
      return { status_code = 200, body = linux_downloads }
    end,
  }
end

package.preload.json = function()
  return {
    decode = function()
      return { Tarballs = archive_records }
    end,
  }
end

package.path = "./lib/?.lua;" .. package.path
OS_TYPE = "linux"
ARCH_TYPE = "amd64"

local util = require("util")
local versions = util.get_versions()
local found = {}
for _, version in ipairs(versions) do
  found[version.version] = true
end
assert(found["26.7.0"], "current release is missing")
assert(found["9.7.2"], "current LTS release is missing")
assert(found["8.0.33"], "archived release is missing")
-- MySQL respins keep a fourth version component; it must not be dropped.
assert(found["8.4.13.1"], "respin release is missing")
assert(not found["8.4.13"], "respin should not be listed as its three-part release")

local current = util.record_for_version("26.7.0")
assert(current.filename == "mysql-26.7.0-linux-glibc2.28-x86_64.tar.xz")
assert(
  util.download_url(current) == "https://cdn.mysql.com/Downloads/MySQL-26.7/mysql-26.7.0-linux-glibc2.28-x86_64.tar.xz"
)

local respin = util.record_for_version("8.4.13.1")
assert(
  util.download_url(respin)
    == "https://cdn.mysql.com/Downloads/MySQL-8.4/mysql-8.4.13.1-linux-glibc2.28-x86_64.tar.xz"
)
-- A release that has dropped off the downloads page (here, replaced by a
-- respin) installs from MySQL's archives.
local replaced = util.record_for_version("8.4.13")
assert(
  util.download_url(replaced)
    == "https://cdn.mysql.com/archives/mysql-8.4/mysql-8.4.13-linux-glibc2.28-x86_64.tar.xz"
)
assert(not pcall(util.record_for_version, "8.4"), "a series is not a release")
assert(not pcall(util.record_for_version, "26.7"), "a series must not match its three-part release")
assert(not pcall(util.record_for_version, "8.4.99"), "an unknown version must not get the newest release")

local archived = util.record_for_version("8.0.33")
assert(util.sha512(archived) == "archive-checksum")
assert(util.download_url(archived) == "https://cdn.mysql.com/archives/mysql-8.0/mysql-8.0.33-linux.tar.gz")

current_unavailable = true
versions = util.get_versions()
assert(#versions == 1 and versions[1].version == "8.0.33", "archives should remain available")
current_unavailable = false

archive_unavailable = true
versions = util.get_versions()
found = {}
for _, version in ipairs(versions) do
  found[version.version] = true
end
assert(found["26.7.0"] and found["9.7.2"], "current releases should remain available")
assert(not found["8.0.33"], "unavailable archives should be omitted")
current = util.record_for_version("26.7.0")
assert(current.filename == "mysql-26.7.0-linux-glibc2.28-x86_64.tar.xz")
archive_unavailable = false

-- Transport errors (nil, err) from one source must not hide the other.
fail_archives = true
versions = util.get_versions()
found = {}
for _, version in ipairs(versions) do
  found[version.version] = true
end
assert(found["26.7.0"] and not found["8.0.33"], "current releases survive archive transport error")
fail_archives = false
fail_current = true
versions = util.get_versions()
assert(#versions == 1 and versions[1].version == "8.0.33", "archives survive current transport error")
fail_current = false
fail_all = true
assert(#util.get_versions() == 0, "both sources failing yields an empty list")
fail_all = false

-- dbdeployer labels ARM Linux archives "aarch64".
table.insert(archive_records, {
  flavor = "mysql",
  minimal = false,
  OS = "Linux",
  arch = "aarch64",
  version = "8.0.34",
  url = "https://dev.mysql.com/get/Downloads/MySQL-8.0/mysql-8.0.34-linux-arm.tar.gz",
})
ARCH_TYPE = "arm64"
package.loaded.util = nil
util = require("util")
assert(util.record_for_version("8.0.34").arch == "aarch64", "aarch64 archive should match arm64")
ARCH_TYPE = "amd64"

-- Official vfox has no http.try_get; http.get returns resp, err there.
local real_http = package.preload.http
package.preload.http = function()
  local h = real_http()
  h.get, h.try_get = h.try_get, nil
  return h
end
package.loaded.http, package.loaded.util = nil, nil
util = require("util")
assert(util.record_for_version("26.7.0").filename:find("x86_64", 1, true), "http.get fallback")
package.preload.http = real_http
package.loaded.http, package.loaded.util = nil, nil
util = require("util")

-- An amd64-only archive must not be selected on arm64.
ARCH_TYPE = "arm64"
package.loaded.util = nil
util = require("util")
local ok = pcall(util.record_for_version, "8.0.33")
assert(not ok, "amd64 archive must not be used on arm64")

-- Windows is unsupported and must fail before any download is chosen.
OS_TYPE = "windows"
ARCH_TYPE = "amd64"
package.loaded.util = nil
util = require("util")
ok = pcall(util.record_for_version, "26.7.0")
assert(not ok, "windows should be rejected")

OS_TYPE = "darwin"
ARCH_TYPE = "arm64"
package.loaded.util = nil
util = require("util")
current = util.record_for_version("26.7.0")
assert(current.filename == "mysql-26.7.0-macos15-arm64.tar.gz")
assert(
  util.download_url(util.record_for_version("8.4.13"))
    == "https://cdn.mysql.com/archives/mysql-8.4/mysql-8.4.13-macos15-arm64.tar.gz"
)

-- metadata.lua runs on every plugin metadata load, so it must stay pure data.
-- Anything that shells out or reads host state fails the suite here.
local real_execute, real_popen, real_open = os.execute, io.popen, io.open
os.execute = function(command)
  error("metadata.lua must not spawn processes: " .. tostring(command))
end
io.popen = function(command)
  error("metadata.lua must not spawn processes: " .. tostring(command))
end
io.open = function(path, ...)
  if path == "/etc/os-release" then
    error("metadata.lua must not read host state: " .. path)
  end
  return real_open(path, ...)
end
dofile("metadata.lua")
os.execute, io.popen, io.open = real_execute, real_popen, real_open

assert(#PLUGIN.systemDependencies == 3)
assert(PLUGIN.systemDependencies[1].sharedlib == "libncurses.so.6")
assert(PLUGIN.systemDependencies[1].packages.apt == "libncurses6")
assert(PLUGIN.systemDependencies[1].packages.apk == nil)
assert(PLUGIN.systemDependencies[3].sharedlib == "libnuma.so.1")
assert(PLUGIN.systemDependencies[3].packages.apt == "libnuma1")
assert(PLUGIN.systemDependencies[3].packages.apk == nil)

-- libaio is the one package the time_t transition renamed: mise asks apt which
-- candidate exists, newest name first. libncurses6/libnuma1 were not renamed,
-- so they stay single names.
local libaio_apt = PLUGIN.systemDependencies[2].packages.apt
assert(type(libaio_apt) == "table", "libaio apt hint should list candidates")
assert(libaio_apt[1] == "libaio1t64")
assert(libaio_apt[2] == "libaio1")
assert(#libaio_apt == 2)
assert(PLUGIN.systemDependencies[2].packages.apk == nil)

print("ok")

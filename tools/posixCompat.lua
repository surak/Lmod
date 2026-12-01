--------------------------------------------------------------------------
-- luaposix > 37.0 removed the legacy top-level APIs (posix.stat,
-- posix.uname, posix.gettimeofday, posix.getpid, posix.hostid,
-- posix.openlog, ...) and replaced them with stubs that raise an error.
-- This module re-installs the legacy behaviour on the "posix" table,
-- built on top of the posix.* submodules, so the rest of Lmod (and
-- modulefiles run in the sandbox) keep working with any luaposix.
--
-- It must be required before any module caches e.g. "posix.stat" in a
-- local.  Requiring it multiple times is harmless.
--------------------------------------------------------------------------

_G._DEBUG   = false               -- Required by the new lua posix
local posix = require("posix")

if (posix.__lmod_compat) then
   return posix
end

local function optreq(name)
   local ok, m = pcall(require, name)
   if (ok) then return m end
   return nil
end

-- Returns true when posix[name] is missing or is one of the
-- "removed after luaposix 37.0" stubs.
local function needsCompat(name)
   local f = posix[name]
   if (type(f) ~= "function") then return true end
   local ok, msg = pcall(f)
   return (not ok) and type(msg) == "string" and msg:find("was removed after luaposix",1,true) ~= nil
end

local function select(fields, map)
   if (#fields == 1 and type(fields[1]) == "table") then
      fields = fields[1]
   end
   if (#fields == 0) then
      return map
   end
   local r = {}
   for i = 1, #fields do
      r[i] = map[fields[i]]
   end
   return (table.unpack or unpack)(r, 1, #fields)
end

local P_stat    = optreq("posix.sys.stat")
local P_unistd  = optreq("posix.unistd")
local P_utsname = optreq("posix.sys.utsname")
local P_time    = optreq("posix.sys.time")
local P_syslog  = optreq("posix.syslog")
local P_base    = optreq("posix._base")

if (P_stat and needsCompat("stat")) then
   local S = P_stat
   local function filetype(mode)
      if     (S.S_ISREG(mode)  ~= 0) then return "regular"
      elseif (S.S_ISLNK(mode)  ~= 0) then return "link"
      elseif (S.S_ISDIR(mode)  ~= 0) then return "directory"
      elseif (S.S_ISCHR(mode)  ~= 0) then return "character device"
      elseif (S.S_ISBLK(mode)  ~= 0) then return "block device"
      elseif (S.S_ISFIFO(mode) ~= 0) then return "fifo"
      elseif (S.S_ISSOCK(mode) ~= 0) then return "socket"
      end
      return "?"
   end
   local pushmode = P_base and P_base.pushmode
   rawset(posix, "stat", function(path, ...)
      local info = S.lstat(path)
      if (info == nil) then return nil end
      return select({...}, {
         dev   = info.st_dev,
         ino   = info.st_ino,
         mode  = pushmode and pushmode(info.st_mode) or info.st_mode,
         nlink = info.st_nlink,
         uid   = info.st_uid,
         gid   = info.st_gid,
         size  = info.st_size,
         atime = info.st_atime,
         mtime = info.st_mtime,
         ctime = info.st_ctime,
         type  = filetype(info.st_mode),
      })
   end)
end

if (P_utsname and needsCompat("uname")) then
   rawset(posix, "uname", function(spec)
      local u = P_utsname.uname()
      spec = spec or "%s %n %r %v %m"
      return (spec:gsub("%%(.)", function(s)
         if     (s == "%") then return "%"
         elseif (s == "m") then return u.machine
         elseif (s == "n") then return u.nodename
         elseif (s == "r") then return u.release
         elseif (s == "s") then return u.sysname
         elseif (s == "v") then return u.version
         end
         error("bad argument #1 to 'uname' (invalid format option '" .. s .. "')", 2)
      end))
   end)
end

if (P_time and needsCompat("gettimeofday")) then
   rawset(posix, "gettimeofday", function()
      local tv = P_time.gettimeofday()
      return {sec = tv.tv_sec, usec = tv.tv_usec}
   end)
end

if (P_unistd and needsCompat("getpid")) then
   local U = P_unistd
   rawset(posix, "getpid", function(...)
      return select({...}, {
         egid = U.getegid(), euid = U.geteuid(),
         gid  = U.getgid(),  uid  = U.getuid(),
         pgrp = U.getpgrp(), pid  = U.getpid(),
         ppid = U.getppid(),
      })
   end)
end

if (P_unistd and P_unistd.gethostid and needsCompat("hostid")) then
   rawset(posix, "hostid", P_unistd.gethostid)
end

if (P_syslog and needsCompat("openlog")) then
   local optMap = { c = P_syslog.LOG_CONS, n = P_syslog.LOG_NDELAY, p = P_syslog.LOG_PID }
   rawset(posix, "openlog", function(ident, optstr, facility)
      local option = 0
      for c in (optstr or ""):gmatch(".") do
         local v = optMap[c]
         if (v == nil) then
            error("bad argument #2 to 'openlog' (invalid openlog option '" .. c .. "')", 2)
         end
         -- options are distinct single bits, so addition == bitwise or
         if (option % (2*v) < v) then option = option + v end
      end
      return P_syslog.openlog(ident, option, facility)
   end)
end

rawset(posix, "__lmod_compat", true)
return posix

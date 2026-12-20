# Ini.cpp hardening for iOS sandbox paths (same fix as RSDKv3-iOSmodda ios-v1.3.0): 1 KB path/line buffers,
# bounded line reads (long mod.ini Description= lines overflowed a 0x100 buffer).
import sys, re
p = sys.argv[1]; s = open(p).read(); n0 = s
s = s.replace('char pathBuffer[0x80];', 'char pathBuffer[0x400];')
s = s.replace('    char buf[0x100];\n    char section[0x40];', '    char buf[0x400];\n    char section[0x40];')
old = '''            ret  = (int)fRead(&buf[strLen++], sizeof(byte), 1, f);
            flag = ret == 0;
            if (ret == 0) {
                strLen--;
                break;
            }
            if (buf[strLen - 1] == '\\n')
                break;'''
new = '''            char c = 0;
            ret    = (int)fRead(&c, sizeof(byte), 1, f);
            flag   = ret == 0;
            if (ret == 0)
                break;
            if (strLen < (int)sizeof(buf) - 1) // overlong lines are cut, not overflowed
                buf[strLen++] = c;
            if (c == '\\n')
                break;'''
cnt = s.count(old)
s = s.replace(old, new)
s = s.replace('sscanf(buf, "[%[^][]]", section)', 'sscanf(buf, "[%63[^][]]", section)')
for a in ['key', 'value']:
    pass
open(p, 'w').write(s)
print(p, 'read-loops patched:', cnt, 'changed:', s != n0)

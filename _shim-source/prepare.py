# Applies the web-only shims to a COPY of the app source. App logic is untouched.
import os,re,sys
root=sys.argv[1]; lib=os.path.join(root,'lib')
for d,_,fs in os.walk(lib):
    for f in fs:
        if not f.endswith('.dart') or f=='web_io.dart': continue
        p=os.path.join(d,f); s=open(p,encoding='utf-8').read(); o=s
        rel=os.path.relpath(os.path.join(lib,'web_io.dart'),d).replace('\\','/')
        s=re.sub(r"import 'dart:io'( (show|hide) [^;]*)?;","import '%s'%s; // WEB-SHIM"%(rel,r'\1' if False else ''),s)
        s=s.replace("import 'package:path_provider/path_provider.dart';","// WEB-SHIM: path_provider replaced by web_io.dart")
        s=re.sub(r"import 'package:sqflite_common_ffi/sqflite_ffi.dart'[^;]*;","import 'package:sqflite_common/sqflite.dart'; import 'package:sqflite_common_ffi_web/sqflite_ffi_web.dart'; // WEB-SHIM",s)
        s=s.replace('singleInstance: false','singleInstance: true')  # WEB-SHIM: web factory requires it
        s=s.replace("path = p.join(f.path, 'gym.db');","path = p.join(f.path, 'gym.db'); await webResetDbs(path); // WEB-SHIM")
        s=s.replace('Image.file(','WebImage.file(').replace('FileImage(File','WebFileImage(File')
        s=s.replace("sqfliteFfiInit();","")
        s=s.replace("databaseFactory = databaseFactoryFfi;","databaseFactory = databaseFactoryFfiWebNoWebWorker; // WEB-SHIM")
        if s!=o: open(p,'w',encoding='utf-8').write(s)

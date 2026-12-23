import 'dart:io';

import 'package:sembast/sembast_io.dart';

final localFactory = databaseFactoryIo;
String testLocation(String name) => '${Directory.systemTemp.path}/$name';

import 'package:sqflite_common/sqlite_api.dart';

/// Which outlet, device and employee this tablet is using.
class DeviceContext {
  final String outletId;
  final String deviceId;
  final String employeeId;
  const DeviceContext(this.outletId, this.deviceId, this.employeeId);
}

/// Temporary sample data so the billing screen can be tried before the master-data screens exist.
/// Does nothing when the database already holds an outlet.
Future<DeviceContext> seedDemoIfEmpty(Database db) async {
  final n = (await db.rawQuery('SELECT COUNT(*) AS c FROM outlet')).first['c'] as int;
  if (n == 0) {
    await db.transaction((t) async {
      await t.execute("INSERT INTO outlet VALUES ('o1','A','Barakar','19',1)");
      await t.execute("INSERT INTO device VALUES ('d1','o1','2',1)");
      await t.execute("INSERT INTO employee VALUES ('e1','Priya','BILLING',300)");
      await t.execute(
          "INSERT INTO sku VALUES "
          "('tmt12','TMT Bar 12 mm','kg','kg',1000,'7214',1800,6200,1),"
          "('cement','Cement 50 kg bag','bag','kg',50000,'2523',2800,38500,1),"
          "('pipe','PVC Pipe 6 m','pc','pc',1000,'3917',1800,24000,1),"
          "('paint','Emulsion 20 L','pc','pc',1000,'3209',1800,420000,1)");
      await t.execute("INSERT INTO stock_movement VALUES "
          "('op1','o1','tmt12',5000000,'OPENING','OPENING','seed','d1','seed'),"
          "('op2','o1','cement',2000000,'OPENING','OPENING','seed','d1','seed'),"
          "('op3','o1','pipe',200000,'OPENING','OPENING','seed','d1','seed'),"
          "('op4','o1','paint',50000,'OPENING','OPENING','seed','d1','seed')");
    });
  }
  return const DeviceContext('o1', 'd1', 'e1');
}

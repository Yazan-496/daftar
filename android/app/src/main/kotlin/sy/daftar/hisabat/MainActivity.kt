package sy.daftar.hisabat

import io.flutter.embedding.android.FlutterActivity

// Deliberately bare. A MethodChannel here once exposed ANDROID_ID, back when a
// licence was bound to the handset. Licences are now bound to a subscription
// number kept in the ledger so they survive a change of phone, and dead
// platform code that looks load-bearing is worse than none.
class MainActivity : FlutterActivity()

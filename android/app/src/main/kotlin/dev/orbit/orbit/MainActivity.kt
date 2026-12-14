package dev.orbit.orbit

import android.Manifest
import android.content.Intent
import android.content.Context
import android.content.pm.PackageManager
import android.app.usage.UsageStatsManager
import android.app.usage.UsageEvents
import android.graphics.pdf.PdfRenderer
import android.location.LocationManager
import android.os.Build
import android.os.ParcelFileDescriptor
import android.os.CancellationSignal
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    private var request: MethodChannel.Result? = null
    private var signal: CancellationSignal? = null
    private var bridge: MethodChannel? = null

    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        bridge = MethodChannel(engine.dartExecutor.binaryMessenger, "orbit/device")
        bridge?.setMethodCallHandler { call, result ->
            try {
                when(call.method) {
                    "locate" -> {
                        if(request!=null || Build.VERSION.SDK_INT < 30) result.success(null)
                        else {
                            request=result
                            if(checkSelfPermission(Manifest.permission.ACCESS_COARSE_LOCATION)!=PackageManager.PERMISSION_GRANTED)
                                requestPermissions(arrayOf(Manifest.permission.ACCESS_COARSE_LOCATION), 741)
                            else locate()
                        }
                    }
                    "usageSettings" -> {startActivity(Intent(Settings.ACTION_USAGE_ACCESS_SETTINGS));result.success(null)}
                    "usage" -> {
                        val manager=getSystemService(Context.USAGE_STATS_SERVICE) as UsageStatsManager
                        val start=call.argument<Long>("start")!!
                        val events=manager.queryEvents(start,System.currentTimeMillis())
                        val rows=mutableListOf<List<Any>>()
                        val event=UsageEvents.Event()
                        while(events!=null && events.hasNextEvent()){
                            events.getNextEvent(event)
                            if(event.eventType in listOf(1,2,16,18,26))
                                rows.add(listOf(event.timeStamp,event.packageName?:"",event.eventType))
                        }
                        result.success(rows)
                    }
                    "shared" -> {
                        val src=intent
                        if(src.action!=Intent.ACTION_SEND)result.success(null)
                        else {
                            val text=src.getStringExtra(Intent.EXTRA_TEXT).orEmpty()
                            val uri=src.getParcelableExtra<android.net.Uri>(Intent.EXTRA_STREAM)
                            val type=src.type.orEmpty()
                            var data:ByteArray?=null
                            if(uri!=null && uri.scheme=="content" && (type.startsWith("image/") || type=="application/pdf")){
                                contentResolver.openInputStream(uri)?.use { stream ->
                                    val output=java.io.ByteArrayOutputStream()
                                    val buf=ByteArray(65536)
                                    while(true){
                                        val n=stream.read(buf)
                                        if(n<0)break
                                        require(output.size()+n<=33554432)
                                        output.write(buf,0,n)
                                    }
                                    data=output.toByteArray()
                                }
                            }
                            setIntent(Intent())
                            result.success(mapOf("text" to text,"bytes" to data,"mime" to type))
                        }
                    }
                    "pdf" -> {
                        val file=File(call.argument<String>("path")!!)
                        Thread {
                            val text=runCatching {
                                if(Build.VERSION.SDK_INT<35) "" else
                                PdfRenderer(ParcelFileDescriptor.open(file,ParcelFileDescriptor.MODE_READ_ONLY)).use { pdf ->
                                    (0 until minOf(pdf.pageCount,100)).joinToString("\n") { i ->
                                        pdf.openPage(i).use { page -> page.textContents.joinToString("\n"){it.text} }
                                    }.take(200000)
                                }
                            }.getOrDefault("")
                            runOnUiThread {result.success(text)}
                        }.start()
                    }
                    else -> result.notImplemented()
                }
            } catch(e:Exception){ if(call.method=="locate")request=null;result.error("device","设备功能不可用",null) }
        }
    }
    override fun onNewIntent(intent:Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        if(intent.action==Intent.ACTION_SEND)bridge?.invokeMethod("incoming",null)
    }
    override fun onRequestPermissionsResult(code:Int,permissions:Array<out String>,grants:IntArray) {
        super.onRequestPermissionsResult(code,permissions,grants)
        if(code==741)locate()
    }
    private fun locate(){
        val pending=request?:return
        if(Build.VERSION.SDK_INT<30 || checkSelfPermission(Manifest.permission.ACCESS_COARSE_LOCATION)!=PackageManager.PERMISSION_GRANTED){
            request=null;pending.success(null);return
        }
        val cancel=CancellationSignal()
        signal=cancel
        val manager=getSystemService(Context.LOCATION_SERVICE) as LocationManager
        try {
            manager.getCurrentLocation(LocationManager.NETWORK_PROVIDER,cancel,mainExecutor){ loc ->
                if(request===pending){request=null;pending.success(loc?.let{listOf(it.latitude,it.longitude)})}
            }
            Handler(Looper.getMainLooper()).postDelayed({
                if(request===pending){cancel.cancel();request=null;pending.success(null)}
            },15000)
        }catch(e:Exception){request=null;pending.success(null)}
    }
    override fun onDestroy(){signal?.cancel();super.onDestroy()}
}

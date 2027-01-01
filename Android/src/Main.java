package fr.jgrosjean.skiomigo;

import android.app.*;
import android.content.*;
import android.location.*;
import android.net.Uri;
import android.os.*;
import android.webkit.*;
import android.widget.Toast;
import java.io.*;
import java.util.*;
import org.json.*;
import static android.Manifest.permission.*;

public final class Main extends Activity implements LocationListener {
    WebView web;
    ValueCallback<Uri[]> picker;
    File movie(){return new File(getFilesDir(),"story");}
    File draft(){return new File(getCacheDir(),"render");}
    File films(){return new File(getFilesDir(),"film");}
    void saveVideo(){
        String ext=prefs.getString("video","webm");
        startActivityForResult(new Intent(Intent.ACTION_CREATE_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE)
            .setType("video/"+ext).putExtra(Intent.EXTRA_TITLE,"Skiomigo."+ext),7);
    }
    SharedPreferences prefs;
    long exportId;
    boolean pending, visible;
    static final String ROOT="https://appassets.androidplatform.net/";
    public void onCreate(Bundle state){
        super.onCreate(state);
        prefs=getSharedPreferences("prefs",0);
        if(state!=null)exportId=state.getLong("export");
        web=new WebView(this);
        setContentView(web);
        getWindow().getDecorView().setSystemUiVisibility(0x2010);
        if(Build.VERSION.SDK_INT>=35)web.setOnApplyWindowInsetsListener((v,i)->{
            android.graphics.Insets a=i.getInsets(android.view.WindowInsets.Type.systemBars()|android.view.WindowInsets.Type.displayCutout()|android.view.WindowInsets.Type.ime());
            ((android.view.View)v.getParent()).setPadding(a.left,a.top,a.right,a.bottom);
            return android.view.WindowInsets.CONSUMED;
        });
        WebSettings s=web.getSettings();
        s.setJavaScriptEnabled(true);s.setDomStorageEnabled(true);
        s.setAllowFileAccess(false);s.setAllowContentAccess(false);
        web.setWebViewClient(new WebViewClient(){
            public boolean shouldOverrideUrlLoading(WebView w,WebResourceRequest req){return true;}
            public WebResourceResponse shouldInterceptRequest(WebView w,WebResourceRequest req){
                String url=req.getUrl().toString();
                if(url.startsWith(ROOT)){
                    String name=url.substring(ROOT.length());
                    if(name.matches("film[0-9]\\.mp4"))try{
                        return new WebResourceResponse("video/mp4",null,new FileInputStream(new File(films(),name)));
                    }catch(IOException ignored){}
                    String type=name.endsWith(".js")?"application/javascript":name.endsWith(".css")?"text/css":
                        name.endsWith(".png")?"image/png":name.endsWith(".json")?"application/json":"text/html";
                    if(name.matches("[a-zA-Z0-9._-]+"))try{
                        return new WebResourceResponse(type,"UTF-8",getAssets().open(name));
                    }catch(IOException ignored){}
                }
                if(url.startsWith("https://api.open-meteo.com/v1/forecast?"))return null;
                return new WebResourceResponse("text/plain","UTF-8",null);
            }
        });
        web.setWebChromeClient(new WebChromeClient(){
            public boolean onShowFileChooser(WebView view,ValueCallback<Uri[]> callback,FileChooserParams params){
                if(picker!=null)picker.onReceiveValue(null);
                picker=callback;
                try{
                    startActivityForResult(new Intent(Intent.ACTION_OPEN_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE)
                        .setType("image/*").putExtra(Intent.EXTRA_ALLOW_MULTIPLE,true),6);
                }catch(ActivityNotFoundException e){picker=null;callback.onReceiveValue(null);}
                return true;
            }
        });
        web.addJavascriptInterface(new Bridge(),"Device");
        web.loadUrl(ROOT+"index.html");
    }
    void message(String msg){runOnUiThread(()->Toast.makeText(this,msg,Toast.LENGTH_LONG).show());}
    boolean fine(){return checkSelfPermission(ACCESS_FINE_LOCATION)==0;}
    void locate(){
        if(!visible || !fine())return;
        try{getSystemService(LocationManager.class).requestLocationUpdates(LocationManager.GPS_PROVIDER,3000,0,this);}
        catch(Exception ignored){}
    }
    void request(boolean start){
        pending=start;
        if(!fine()){
            requestPermissions(new String[]{ACCESS_FINE_LOCATION,ACCESS_COARSE_LOCATION},1);return;
        }
        LocationManager gps=getSystemService(LocationManager.class);
        if(!gps.isProviderEnabled(LocationManager.GPS_PROVIDER)){
            startActivity(new Intent(android.provider.Settings.ACTION_LOCATION_SOURCE_SETTINGS));return;
        }
        locate();
        if(start && Tracker.active==0){
            if(Build.VERSION.SDK_INT>=33 && checkSelfPermission(POST_NOTIFICATIONS)!=0 && !prefs.contains("asked")){
                prefs.edit().putBoolean("asked",true).apply();
                requestPermissions(new String[]{POST_NOTIFICATIONS},2);return;
            }
            try{startForegroundService(new Intent(this,Tracker.class));}
            catch(RuntimeException e){message("Impossible de démarrer le suivi GPS");}
        }
    }
    public void onRequestPermissionsResult(int code,String[] permissions,int[] results){
        super.onRequestPermissionsResult(code,permissions,results);
        if(fine())request(pending);
        else new AlertDialog.Builder(this).setMessage("Autorisez la position précise pour suivre vos descentes.")
            .setPositiveButton("Réglages",(d,i)->startActivity(new Intent(android.provider.Settings.ACTION_APPLICATION_DETAILS_SETTINGS,Uri.parse("package:"+getPackageName()))))
            .setNegativeButton(android.R.string.cancel,null).show();
    }
    public void onLocationChanged(Location l){if(l.hasAccuracy()&&l.getAccuracy()<=40)Tracker.fix=l;}
    public void onProviderDisabled(String provider){}
    public void onProviderEnabled(String provider){}
    public void onStatusChanged(String provider,int status,Bundle extras){}
    protected void onResume(){super.onResume();visible=true;web.onResume();locate();web.evaluateJavascript("window.filmed && filmed()",null);}
    protected void onPause(){visible=false;getSystemService(LocationManager.class).removeUpdates(this);web.onPause();super.onPause();}
    protected void onDestroy(){web.destroy();super.onDestroy();}
    public void onBackPressed(){web.evaluateJavascript("window.back && back()",r->{if(!"true".equals(r))moveTaskToBack(true);});}
    protected void onSaveInstanceState(Bundle b){super.onSaveInstanceState(b);b.putLong("export",exportId);}
    protected void onActivityResult(int code,int result,Intent data){
        super.onActivityResult(code,result,data);
        if(code==6 && picker!=null){
            ArrayList<Uri> uris=new ArrayList<>();
            if(result==RESULT_OK && data!=null){
                ClipData clips=data.getClipData();
                if(clips!=null){
                    for(int i=0;i<Math.min(16,clips.getItemCount());i++)uris.add(clips.getItemAt(i).getUri());
                }else if(data.getData()!=null)uris.add(data.getData());
            }
            uris.removeIf(u->u==null || !"content".equals(u.getScheme()) || checkUriPermission(u,android.os.Process.myPid(),android.os.Process.myUid(),Intent.FLAG_GRANT_READ_URI_PERMISSION)!=0);
            picker.onReceiveValue(uris.isEmpty()?null:uris.toArray(new Uri[0]));picker=null;
        }
        if(code==7 && result==RESULT_OK && data!=null && data.getData()!=null){
            new Thread(()->{
                try(InputStream in=new FileInputStream(movie()); OutputStream out=getContentResolver().openOutputStream(data.getData())){
                    byte[] buf=new byte[65536];int n;
                    while((n=in.read(buf))!=-1)out.write(buf,0,n);
                    message("Vidéo enregistrée");
                }catch(Exception e){message("Échec de la copie");}
            }).start();
        }
        if(code==5 && result==RESULT_OK && data!=null && data.getData()!=null){
            long id=exportId;
            new Thread(()->{
                try{Tracks.export(this,id,getContentResolver().openOutputStream(data.getData()));message("GPX ✓");}
                catch(Exception e){message("Échec de l’export GPX");}
            }).start();
        }
    }
    final class Bridge {
        @JavascriptInterface public boolean videoChunk(String b64,boolean append){
            try(FileOutputStream out=new FileOutputStream(draft(),append)){
                out.write(android.util.Base64.decode(b64,android.util.Base64.DEFAULT));return true;
            }catch(Exception e){return false;}
        }
        @JavascriptInterface public boolean finishMovie(boolean mp4){
            if(draft().length()<1024 || !draft().renameTo(movie()))return false;
            prefs.edit().putString("video",mp4?"mp4":"webm").apply();return true;
        }
        @JavascriptInterface public void cancelMovie(){draft().delete();}
        @JavascriptInterface public boolean hasMovie(){return movie().isFile();}
        @JavascriptInterface public void save(){runOnUiThread(Main.this::saveVideo);}
        @JavascriptInterface public void removeMovie(){movie().delete();}
        @JavascriptInterface public String asset(String name){
            if(!name.matches("[a-z0-9-]+\\.json"))return "{}";
            try(InputStream in=getAssets().open(name)){byte[] b=new byte[in.available()];new DataInputStream(in).readFully(b);return new String(b,"UTF-8");}
            catch(IOException e){return "{}";}
        }
        /** Profils fins des pistes, en base 64. */
        @JavascriptInterface public String details(){
            try(InputStream in=getAssets().open("ski-detail.bin")){
                byte[] b=new byte[in.available()];
                new DataInputStream(in).readFully(b);
                return android.util.Base64.encodeToString(b,android.util.Base64.NO_WRAP);
            }catch(IOException e){return "";}
        }
        private java.nio.ByteBuffer profiles;
        private final java.util.Map<Long,int[]> ranges=new java.util.HashMap<>();
        /** Profil fin d'une autre piste nommée, d'après l'empreinte de son tracé, en base 64. */
        @JavascriptInterface public synchronized String profile(String signature){
            try{
                if(profiles==null){
                    try(android.content.res.AssetFileDescriptor file=getAssets().openFd("ski-profiles.bin");FileInputStream in=file.createInputStream()){
                        java.nio.ByteBuffer b=in.getChannel().map(java.nio.channels.FileChannel.MapMode.READ_ONLY,file.getStartOffset(),file.getLength()).order(java.nio.ByteOrder.LITTLE_ENDIAN);
                        if(b.getInt(0)==0x31304453)for(int i=4;i+12<=b.limit();){
                            int end=i+12+Math.max(0,(b.getShort(i+8)&65535)-1);
                            if(end>b.limit())break;
                            ranges.put(b.getLong(i),new int[]{i+8,end});
                            i=end;
                        }
                        profiles=b;
                    }
                }
                int[] range=ranges.get(Long.parseUnsignedLong(signature));
                if(range==null)return "";
                byte[] out=new byte[range[1]-range[0]];
                java.nio.ByteBuffer view=profiles.duplicate();
                view.position(range[0]);view.get(out);
                return android.util.Base64.encodeToString(out,android.util.Base64.NO_WRAP);
            }catch(IOException|RuntimeException e){return "";}
        }
        /** Une piste courte occupe-t-elle un bon joueur assez longtemps ? `points` : lat,lon,altitude à la suite. */
        @JavascriptInterface public boolean lasting(String difficulty,boolean profiled,boolean powder,String points){
            try{
                String[] values=points.split(",");
                double[] track=new double[values.length];
                for(int i=0;i<track.length;i++)track[i]=Double.parseDouble(values[i]);
                Slope course=Slope.of(track,true,difficulty,profiled,Slope.Event.GIANT,powder);
                return course!=null && Descent.lasting(course);
            }catch(RuntimeException e){return false;}
        }
        /** Position exacte refusée : les relevés au kilomètre près sont inutilisables. */
        @JavascriptInterface public boolean approximate(){return !fine() && checkSelfPermission(ACCESS_COARSE_LOCATION)==0;}
        @JavascriptInterface public void permissions(){
            runOnUiThread(()->startActivity(new Intent(android.provider.Settings.ACTION_APPLICATION_DETAILS_SETTINGS,Uri.parse("package:"+getPackageName()))));
        }
        /** Un domaine européen, compressé en DEFLATE brut dans europe.bin. */
        @JavascriptInterface public String plan(int offset,int size,int raw){
            if(offset<4 || size<=0 || raw<=0 || raw>32000000)return "{\"runs\":[],\"lifts\":[]}";
            java.util.zip.Inflater inflater=new java.util.zip.Inflater(true);
            try(android.content.res.AssetFileDescriptor file=getAssets().openFd("europe.bin"); FileInputStream in=file.createInputStream()){
                in.skip(offset);
                byte[] packed=new byte[size],plan=new byte[raw];
                new DataInputStream(in).readFully(packed);
                inflater.setInput(packed);
                int n=0;
                while(n<raw && !inflater.finished()){int k=inflater.inflate(plan,n,raw-n);if(k==0)break;n+=k;}
                if(n!=raw)throw new IOException();
                return new String(plan,"UTF-8");
            }catch(Exception e){return "{\"runs\":[],\"lifts\":[]}";}
            finally{inflater.end();}
        }
        @JavascriptInterface public void play(String request){
            File folder=new File(getFilesDir(),"jeu");
            folder.mkdirs();
            try(FileOutputStream out=new FileOutputStream(new File(folder,"pistes.json"))){out.write(request.getBytes("UTF-8"));}
            catch(IOException e){message("Impossible de préparer la piste");return;}
            // Les films du montage précédent ne servent plus.
            File[] old=Main.this.films().listFiles();
            if(old!=null)for(File f:old)f.delete();
            runOnUiThread(()->startActivity(new Intent(Main.this,Game.class)));
        }
        /** Films rendus par le jeu : début et durée de chacun. « null » si rien n'a été fait. */
        @JavascriptInterface public String films(){
            try(InputStream in=new FileInputStream(new File(Main.this.films(),"fini.json"))){byte[] b=new byte[in.available()];new DataInputStream(in).readFully(b);return new String(b,"UTF-8");}
            catch(IOException e){return "null";}
        }
        /** Le film d'une seule descente devient la dernière vidéo. */
        @JavascriptInterface public boolean keepFilm(){
            File made=new File(Main.this.films(),"film0.mp4");
            new File(Main.this.films(),"fini.json").delete();
            if(made.length()<1024 || !made.renameTo(movie()))return false;
            prefs.edit().putString("video","mp4").apply();return true;
        }
        @JavascriptInterface public void start(boolean record){runOnUiThread(()->request(record));}
        @JavascriptInterface public void stop(){runOnUiThread(()->stopService(new Intent(Main.this,Tracker.class)));}
        @JavascriptInterface public String live(){
            if(!Tracker.error.isEmpty()){message(Tracker.error);Tracker.error="";}
            return Tracker.current;
        }
        @JavascriptInterface public String fix(){
            Location l=Tracker.fix;
            return l!=null && fine() && Math.abs(System.currentTimeMillis()-l.getTime())<15000?
                "["+l.getLatitude()+","+l.getLongitude()+","+l.getAltitude()+"]":"null";
        }
        @JavascriptInterface public void setting(String key,int value){prefs.edit().putInt(key,value).apply();}
        @JavascriptInterface public String ids(){
            JSONArray ids=new JSONArray();
            for(String file:fileList())if(file.matches("[0-9]{13}\\.ski")){
                long id=Long.parseLong(file.substring(0,13));
                if(id!=Tracker.active)ids.put(id);
            }
            return ids.toString();
        }
        @JavascriptInterface public String track(long id,boolean full){
            try{return Tracks.summary(Tracks.read(Main.this,id),id,prefs.getInt("weight",75),full).toString();}
            catch(Exception e){return "null";}
        }
        @JavascriptInterface public void remove(long id){
            if(id!=Tracker.active && !Tracks.file(Main.this,id).delete())message("Suppression impossible");
        }
        @JavascriptInterface public void exportGPX(long id){
            runOnUiThread(()->{
                exportId=id;
                startActivityForResult(new Intent(Intent.ACTION_CREATE_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE)
                    .setType("application/gpx+xml").putExtra(Intent.EXTRA_TITLE,"Skiomigo-"+id+".gpx"),5);
            });
        }
        @JavascriptInterface public void open(String url){
            if(url.startsWith("https://") || url.startsWith("http://") || url.startsWith("mailto:"))runOnUiThread(()->{
                try{startActivity(new Intent(Intent.ACTION_VIEW,Uri.parse(url)));}catch(Exception e){message("Navigateur indisponible");}
            });
        }
    }
}

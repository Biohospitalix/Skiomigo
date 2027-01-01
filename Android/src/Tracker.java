package fr.jgrosjean.skiomigo;

import android.app.*;
import android.content.*;
import android.location.*;
import android.hardware.*;
import android.os.*;
import java.io.*;
import java.util.*;
import static fr.jgrosjean.skiomigo.Engine.*;

public final class Tracker extends Service implements LocationListener,SensorEventListener {
    static volatile String current="null";
    static volatile long active;
    static volatile Location fix;
    static volatile String error="";
    Engine engine=new Engine();
    final Handler timer=new Handler(Looper.getMainLooper());
    LocationManager gps;
    SensorManager sensors;
    SharedPreferences settings;
    DataOutputStream log;
    Point anchor;
    long moved,pause;
    double pressureAlt=Double.NaN;
    final Altitude altitudes=new Altitude();
    String label="";
    public IBinder onBind(Intent intent){return null;}
    public int onStartCommand(Intent intent,int flags,int startId){
        if(log!=null)return START_NOT_STICKY;
        settings=getSharedPreferences("prefs",0);
        active=moved=System.currentTimeMillis();
        error="";
        try{
            getSystemService(NotificationManager.class).createNotificationChannel(
                new NotificationChannel("ski","Skiomigo",NotificationManager.IMPORTANCE_LOW));
            notifyState("Recherche GPS…");
            gps=getSystemService(LocationManager.class);
            sensors=getSystemService(SensorManager.class);
            Sensor baro=sensors.getDefaultSensor(Sensor.TYPE_PRESSURE);
            if(baro!=null)sensors.registerListener(this,baro,SensorManager.SENSOR_DELAY_NORMAL);
            log=new DataOutputStream(new FileOutputStream(Tracks.file(this,active)));
            gps.requestLocationUpdates(LocationManager.GPS_PROVIDER,1000,0,this);
            tick.run();
        }catch(Exception e){fail();}
        return START_NOT_STICKY;
    }
    void fail(){error="Enregistrement interrompu. Vérifiez le GPS, les autorisations et le stockage.";stopSelf();}
    void notifyState(String text){
        if(label.equals(text))return;
        label=text;
        PendingIntent open=PendingIntent.getActivity(this,0,new Intent(this,Main.class),PendingIntent.FLAG_IMMUTABLE);
        startForeground(1,new Notification.Builder(this,"ski").setContentTitle("Skiomigo").setContentText(text)
            .setSmallIcon(android.R.drawable.ic_menu_mylocation).setContentIntent(open).setOngoing(true).build());
    }
    boolean elapsed(String key,int def,long idle){
        int n=settings.getInt(key,def);
        return n>0 && idle>=n*60000L;
    }
    final Runnable tick=new Runnable(){
        public void run(){
            long now=System.currentTimeMillis(), idle=now-moved;
            Calendar c=Calendar.getInstance();
            int minutes=c.get(Calendar.HOUR_OF_DAY)*60+c.get(Calendar.MINUTE);
            if(elapsed("stop",90,idle) || minutes>=settings.getInt("lateTime",990) && elapsed("late",15,idle)){
                stopSelf();return;
            }
            if(pause==0 && elapsed("pause",5,idle))pause=moved;
            try{
                org.json.JSONObject o=Tracks.summary(engine,active,settings.getInt("weight",75),false);
                current=o.put("paused",pause!=0).toString();
                notifyState(pause!=0?"Pause automatique":now-o.optLong("time")>15000?"Recherche GPS…":
                    o.optInt("runs")+" descentes  ·  ↓ "+Math.round(o.optDouble("drop"))+" m");
            }catch(Exception e){fail();return;}
            timer.postDelayed(this,1000);
        }
    };
    public void onSensorChanged(SensorEvent event){
        pressureAlt=SensorManager.getAltitude(SensorManager.PRESSURE_STANDARD_ATMOSPHERE,event.values[0]);
    }
    public void onAccuracyChanged(Sensor sensor,int accuracy){}
    /** Recaler la trace provisoire, en mémoire puis sur le disque. */
    void shift(double by)throws IOException{
        Engine old=engine;
        Engine next=new Engine();
        File file=Tracks.file(this,active), draft=new File(getFilesDir(),"recalage");
        try(DataOutputStream out=new DataOutputStream(new BufferedOutputStream(new FileOutputStream(draft)))){
            for(Point q:old.points){
                Point p=new Point(q.time,q.lat,q.lon,q.alt+by,q.raw);
                if(next.add(p)){next.paused=old.paused;next.append(out,p);}
            }
        }
        log.close();
        if(!draft.renameTo(file))throw new IOException();
        log=new DataOutputStream(new FileOutputStream(file,true));
        if(anchor!=null)anchor=new Point(anchor.time,anchor.lat,anchor.lon,anchor.alt+by,anchor.raw);
        engine=next;
    }
    public void onLocationChanged(Location l){
        if(!l.hasAccuracy() || l.getAccuracy()>40 || l.getTime()<active || l.getTime()>System.currentTimeMillis()+5000)return;
        fix=l;
        Point prev=engine.last();
        if(!l.hasAltitude() && prev==null)return;
        // Sans précision verticale annoncée, garder la confiance accordée jusqu'ici au GPS.
        double precision=!l.hasAltitude()?-1:l.hasVerticalAccuracy()?l.getVerticalAccuracyMeters():15;
        double alt=altitudes.value(l.hasAltitude()?l.getAltitude():prev.alt,precision,pressureAlt,prev==null?Double.NaN:prev.alt,(l.getTime()-active)/1000.);
        if(Double.isNaN(alt))return;
        if(altitudes.shift!=0 && prev!=null)try{shift(altitudes.shift);prev=engine.last();}catch(IOException e){fail();return;}
        long time=l.getTime();
        Point p=engine.sample(time,l.getLatitude(),l.getLongitude(),alt,l.getAccuracy(),
            l.hasSpeed() && (!l.hasSpeedAccuracy() || l.getSpeedAccuracyMetersPerSecond()<5) ? l.getSpeed() : -1);
        if(p==null)return;
        if(anchor==null || anchor.distanceTo(p)>Math.max(40,2*l.getAccuracy()) || Math.abs(anchor.alt-alt)>25){
            moved=time; anchor=p;
            if(pause!=0){engine.paused+=Math.max(0,time-pause);pause=0;}
        }
        if(pause!=0 || !engine.add(p))return;
        try{engine.append(log,p);}catch(IOException e){fail();}
    }
    public void onProviderDisabled(String provider){}
    public void onProviderEnabled(String provider){}
    public void onStatusChanged(String provider,int status,Bundle extras){}
    public void onDestroy(){
        timer.removeCallbacksAndMessages(null);
        if(gps!=null)gps.removeUpdates(this);
        if(sensors!=null)sensors.unregisterListener(this);
        try{if(log!=null)log.close();}catch(IOException e){error="Erreur de sauvegarde";}
        File f=Tracks.file(this,active);
        if(f.length()==0)f.delete();
        current="null"; active=0;
        super.onDestroy();
    }
}

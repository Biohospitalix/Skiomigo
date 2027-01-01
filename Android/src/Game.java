package fr.jgrosjean.skiomigo;

import android.content.Context;
import android.content.res.AssetFileDescriptor;
import android.media.*;
import android.os.*;
import java.io.*;
import java.nio.channels.FileChannel;
import java.nio.charset.StandardCharsets;
import java.util.*;
import java.util.concurrent.*;
import org.godotengine.godot.*;
import org.godotengine.godot.plugin.*;
import org.json.*;

/** Jeu de ski, dans son propre processus. Godot dessine, Java simule, construit le décor et joue le son. */
public final class Game extends GodotActivity {
    @Override public List<String> getCommandLine(){
        List<String> line=new ArrayList<>(super.getCommandLine());
        line.add("--fullscreen");
        line.add("--disable_godot_splash");
        return line;
    }
    @Override public Set<GodotPlugin> getHostPlugins(Godot engine){return Collections.singleton(new Ski(this,engine));}
    @Override protected void onDestroy(){
        super.onDestroy();
        // Godot n'accepte qu'un moteur par processus : le suivant repart de zéro.
        if(isFinishing())android.os.Process.killProcess(android.os.Process.myPid());
    }

    public static final class Ski extends GodotPlugin {
        private final ExecutorService work=Executors.newFixedThreadPool(2);
        private final Audio audio;
        private JSONObject order=new JSONObject();
        private volatile Slope course;
        private volatile Scenery scenery;
        private volatile Plan plan;
        private volatile int phase;
        private volatile double[] reference={0,0};
        private Future<?> building,timing;
        private Descent round=new Descent();
        private Relief.Atlas atlas;
        private final Controls controls=new Controls();
        private Controls.Tilt tilt=new Controls.Tilt();
        private Controls.Lesson lesson;

        private final Game game;

        Ski(Game game,Godot godot){
            super(godot);
            this.game=game;
            audio=new Audio(game);
            try(FileInputStream in=new FileInputStream(new File(game.getFilesDir(),"jeu/pistes.json"))){
                ByteArrayOutputStream out=new ByteArrayOutputStream();
                byte[] part=new byte[65536];
                for(int n;(n=in.read(part))>0;)out.write(part,0,n);
                order=new JSONObject(out.toString("UTF-8"));
            }catch(Exception e){android.util.Log.e("Skiomigo","Piste illisible",e);}
        }
        @Override public String getPluginName(){return "Ski";}
        @Override public void onMainPause(){audio.stop();}
        @Override public void onMainDestroy(){audio.stop();work.shutdownNow();}

        private static double[] numbers(JSONArray list)throws JSONException{
            double[] out=new double[list.length()];
            for(int i=0;i<out.length;i++)out[i]=list.getDouble(i);
            return out;
        }
        private Slope slope(int i,Slope.Event event)throws JSONException{
            JSONObject run=order.getJSONArray("runs").getJSONObject(i);
            JSONArray points=run.getJSONArray("points");
            double[] track=new double[3*points.length()];
            for(int j=0;j<track.length;j++)track[j]=points.getJSONArray(j/3).getDouble(j%3);
            return Slope.of(track,run.optBoolean("named"),run.optString("difficulty","other"),run.optBoolean("profiled"),event,run.optBoolean("powder"));
        }
        /** Remontées de la station, avec leur fiche quand elle existe. */
        private List<Resort.Lift> lifts()throws JSONException{
            List<Resort.Lift> out=new ArrayList<>();
            JSONArray rows=order.optJSONArray("lifts");
            for(int i=0;rows!=null && i<rows.length();i++){
                JSONObject row=rows.getJSONObject(i),f=row.optJSONObject("f");
                Resort.Kind kind=Resort.Kind.of(row.optString("t"));
                JSONObject cairn=f==null?null:f.optJSONObject("cairn");
                Double flow=number(cairn,"up");
                Integer seats=whole(f,"occupancy"),duration=whole(f,"duration");
                Resort.Look look=f==null?new Resort.Look():new Resort.Look(kind,f.optString("report",null),f.optString("maker",null),seats,truth(f,"detachable"),truth(f,"bubble"),
                    number(cairn,"speed"),duration,flow!=null?flow:number(f,"capacity"),row.optDouble("m",0));
                out.add(new Resort.Lift(row.optString("n"),kind,look,numbers(row.getJSONArray("c"))));
            }
            return out;
        }
        private static Double number(JSONObject o,String key){return o==null || o.isNull(key)?null:Double.valueOf(o.optDouble(key));}
        private static Integer whole(JSONObject o,String key){return o==null || o.isNull(key)?null:Integer.valueOf(o.optInt(key));}
        private static Boolean truth(JSONObject o,String key){return o==null || o.isNull(key)?null:Boolean.valueOf(o.optBoolean(key));}
        private byte[] asset(String name)throws IOException{
            try(InputStream in=game.getAssets().open(name)){
                ByteArrayOutputStream out=new ByteArrayOutputStream();
                byte[] part=new byte[65536];
                for(int n;(n=in.read(part))>0;)out.write(part,0,n);
                return out.toByteArray();
            }
        }
        /** Données de relief lues directement dans l'APK, sans copie. */
        private Relief.Archive archive(String name)throws IOException{
            try(AssetFileDescriptor file=game.getAssets().openFd(name);FileInputStream in=file.createInputStream()){
                return new Relief.Archive(in.getChannel().map(FileChannel.MapMode.READ_ONLY,file.getStartOffset(),file.getLength()));
            }
        }

        /** Langue, noms des pistes et réglage d'essai éventuel. */
        @UsedByGodot public String order(){
            try{
                JSONObject out=new JSONObject().put("lang",order.optString("lang","fr")).put("essai",order.optJSONObject("essai"));
                JSONArray names=new JSONArray(),runs=order.getJSONArray("runs");
                for(int i=0;i<runs.length();i++)names.put(new JSONObject().put("name",runs.getJSONObject(i).optString("name")).put("difficulty",runs.getJSONObject(i).optString("difficulty","other")));
                return out.put("runs",names).toString();
            }catch(JSONException e){return "{\"runs\":[]}";}
        }
        @UsedByGodot public String texts(String lang){
            try{return new JSONObject(new String(asset("jeu-langues.json"),StandardCharsets.UTF_8)).optJSONObject(lang)+"";}
            catch(Exception e){return "{}";}
        }
        /** Choisir la piste et l'épreuve, puis construire le décor en arrière-plan. */
        @UsedByGodot public void stage(int index,String wanted){
            if(building!=null)building.cancel(true);
            phase=0;scenery=null;
            try{
                Slope plain=slope(index,Slope.Event.GIANT);
                course=plain==null?null:plain.staged(plain.best(Slope.Event.of(wanted)));
            }catch(JSONException e){course=null;}
            Slope c=course;
            if(c==null){phase=2;return;}
            round=new Descent();
            building=work.submit(()->{
                try{
                    synchronized(this){
                        if(atlas==null)atlas=new Relief.Atlas(archive("mountains.bin"),archive("europe-dem.bin"),archive("ground.bin"),archive("forests.bin"),archive("buildings.bin"),archive("horizon.bin"));
                    }
                    long began=SystemClock.elapsedRealtime();
                    Relief dem=new Relief(atlas,c.track[0],c.track[1]);
                    Scenery made=new Scenery(c,dem,lifts());
                    Plan drawn=null;
                    try{drawn=new Plan(c,dem,order.optJSONArray("lifts"),order.optJSONArray("around"));}
                    catch(JSONException | RuntimeException e){android.util.Log.e("Skiomigo","Plan impossible",e);}
                    android.util.Log.i("Skiomigo","Décor "+(SystemClock.elapsedRealtime()-began)+" ms");
                    if(c==course){plan=drawn;scenery=made;phase=1;}
                }catch(InterruptedException e){/* piste changée */}
                catch(Throwable e){android.util.Log.e("Skiomigo","Décor impossible",e);if(c==course)phase=2;}
            });
        }
        /** 0 en préparation, 1 prêt, 2 impossible. */
        @UsedByGodot public int phase(){return phase;}
        @UsedByGodot public String course(){
            Slope c=course;
            if(c==null)return "{}";
            try{
                JSONArray events=new JSONArray(),gates=new JSONArray(),path=new JSONArray();
                for(Slope.Event e:c.events())events.put(e.id);
                for(Slope.Gate g:c.gates)gates.put(new JSONArray(Arrays.asList(g.distance,g.offset,g.open?Slope.RAMP_HALF:g.clearance(),g.open?1:0)));
                int step=Math.max(1,c.east.length/160);
                for(int i=0;i<c.east.length;i+=i+step<c.east.length?step:Math.max(1,c.east.length-1-i))path.put(c.east[i]).put(c.north[i]);
                return new JSONObject().put("event",c.event.id).put("events",events).put("gates",gates).put("path",path).put("key",c.key)
                    .put("length",c.length).put("jumps",c.jumps()).put("named",c.named).put("powder",c.powder).put("rock",new JSONArray(scenery==null?new float[]{.23f,.27f,.35f}:scenery.rock)).toString();
            }catch(JSONException e){return "{}";}
        }
        @UsedByGodot public String[] meshes(){return scenery.meshes.keySet().toArray(new String[0]);}
        /** part : 0 points, 1 normales, 2 texture, 3 faces, 4 nature du sol. */
        @UsedByGodot public byte[] mesh(String name,int part){
            Scenery.Mesh m=scenery.meshes.get(name);
            return part==0?m.points():part==1?m.normals():part==2?m.uv():part==3?m.faces():m.soil();
        }
        /** Plan du domaine en RGBA, vide s'il manque, puis son centre (est, nord) et son échelle. */
        @UsedByGodot public byte[] plan(){Plan p=plan;return p==null?new byte[0]:p.pixels;}
        @UsedByGodot public double[] plan_place(){Plan p=plan;return p==null?new double[3]:new double[]{p.east,p.north,p.scale};}
        @UsedByGodot public int groves(boolean far){return (far?scenery.far:scenery.near).size();}
        @UsedByGodot public float[] grove(boolean far,int i){return (far?scenery.far:scenery.near).get(i);}
        @UsedByGodot public byte[] axis(boolean right){return Scenery.bytes(right?scenery.rights:scenery.centers,scenery.centers.length);}
        @UsedByGodot public float[] exposure(){return scenery.exposure;}

        /** Nouvelle descente. Entraînement et arcade valent pour toute sa durée. */
        @UsedByGodot public void prepare(String style,boolean training,boolean arcade){
            round=new Descent();
            round.training=training;round.arcade=arcade;
            if(course!=null)round.event=course.event;
            round.style=Descent.Style.valueOf(style.toUpperCase(Locale.ROOT));
            Slope c=course;
            Descent.Style s=round.style;
            if(c==timed && s==style_)return;
            timed=c;style_=s;
            if(timing!=null)timing.cancel(true);
            reference=new double[]{0,0};
            if(c!=null)timing=work.submit(()->{
                try{double[] r=Descent.reference(c,s);if(c==course && s==round.style)reference=r;}
                catch(Throwable e){android.util.Log.e("Skiomigo","Référence impossible",e);}
            });
        }
        private Slope timed;
        private Descent.Style style_;
        @UsedByGodot public double[] medals(){return reference;}
        @UsedByGodot public void play(boolean on){
            round.playing=on;
            if(on)controls.rest();
            else{controls.reset();round.steer=0;round.brake=0;round.tuck=0;}
        }
        /** Mode de commande, sensibilité et largeur de la zone tactile, en points. */
        @UsedByGodot public void handle(String mode,double gain,double width){
            controls.mode(Controls.Mode.valueOf(mode.toUpperCase(Locale.ROOT)));
            controls.gain=gain;controls.width=width;
        }
        /** Contact : 0 posé, 1 déplacé, 2 levé, 3 annulé. */
        @UsedByGodot public void touch(int kind,int id,double x,double y){
            int old=controls.line;
            if(kind==0)controls.began(id,x,y);
            else if(kind==1)controls.moved(id,x,y);
            else if(kind==2)controls.ended(id);
            else controls.cancelled(id);
            if(controls.line!=old)vibrate(10,70);
        }
        @UsedByGodot public void restart(){controls.restart();}
        /** Dessin des touches : tenues (bits), consigne, ligne. */
        @UsedByGodot public double[] hands(){return new double[]{controls.held(),controls.steer,controls.line};}
        /** Gravité reçue. Tant que `settling`, la tenue devient la position neutre. */
        @UsedByGodot public void sense(double x,double y,double z,double dt,boolean settling){
            tilt.read(Controls.Tilt.roll(x,y,z),dt);
            if(settling)tilt.settle();
        }
        @UsedByGodot public void level(boolean start){if(start)tilt=new Controls.Tilt();else tilt.calibrate();}
        @UsedByGodot public void teach(boolean on){lesson=on?new Controls.Lesson(controls.mode()):null;}
        /** Étape (-1 : fini), rang, nombre, avancement. Vide hors tutoriel. */
        @UsedByGodot public double[] lesson(){return lesson==null?new double[0]:new double[]{lesson.step(),lesson.index(),lesson.count(),lesson.progress};}
        /** Placer le skieur pour une prise de vue d'essai. */
        @UsedByGodot public void place(double share){
            Slope c=course;
            round.distance=c.length*Math.min(.95,Math.max(0,share));
            while(round.passed<c.gates.length && c.gates[round.passed].distance<round.distance){round.passed++;round.score++;}
            if(round.passed<c.gates.length)round.lane=c.gates[round.passed].offset;
        }
        @UsedByGodot public void pilot(double limit,boolean fall,String trick){
            Slope c=course;
            round.pilot(c,limit);
            if(round.airborne){round.steer=0;round.brake=0;if(round.airTime>.05 && round.airTime<.15){if(trick.equals("flip"))round.brake=1;else if(trick.equals("spin"))round.steer=1;}}
            if(fall && round.passed<c.gates.length){Slope.Gate g=c.gates[round.passed];round.steer=round.toward(g.offset+(g.offset>0?-1:1)*(g.half+.01));}
        }

        /** Avancer la simulation et renvoyer l'état affiché, dans l'ordre lu par jeu.gd. */
        @UsedByGodot public double[] advance(double dt,boolean piloted){
            Slope c=course;
            Descent r=round;
            if(c==null)return new double[0];
            int passed=r.passed,falls=r.falls,jumps=r.jumps;
            double bumped=r.bumped,load=r.load;
            boolean braking=r.brake>.5;
            if(r.playing && !piloted && dt>0){
                controls.update(dt,tilt.value(),r);
                // Changer pour l'arcade en cours de descente la sort aussi du Top 10.
                if(controls.mode()==Controls.Mode.LANES)r.arcade=true;
            }
            r.advance(dt,c);
            if(lesson!=null && dt>0){
                lesson.watch(r,dt);
                // Une descente suffit : ne pas brider les suivantes.
                if(lesson.step()<0)r.released=true;
            }
            if(r.passed>passed && c.event!=Slope.Event.FREE){
                audio.chime(r.hit>0?1180:196);
                vibrate(r.hit>0?14:60,r.hit>0?90:200);
            }
            if(r.falls>falls){audio.snow.falls++;vibrate(160,255);}
            if(r.bumped!=bumped){audio.snow.falls++;vibrate(60,200);}
            if(r.jumps>jumps){audio.snow.thud=(float)Math.min(1,Math.max(.35,r.impact));audio.snow.thuds++;}
            if(r.load>1.45 && load<=1.45)vibrate(40,180);
            if(!braking && r.brake>.5)vibrate(20,120);
            audio.update(r);
            return new double[]{r.distance,r.lane,r.steer,r.lateral,r.glide,r.grade,r.load,r.tuck,r.brake,r.elapsed,
                r.passed,r.score,r.hit,r.playing?1:0,r.airborne?1:0,r.lift(),r.attitude(),r.rise,r.impact,r.top,
                r.falling?Math.min(1,r.fallTime/r.fallLong):-1,r.fallSide,r.straddled?1:0,r.falls,r.jumps,r.points(),r.total(),
                r.landTime,r.landAir,r.landLength,r.landPoints,r.landBoosted?1:0,r.landClean?1:0,r.speed(c),r.finished(c)?1:0,
                r.heading,r.skid,r.spin,r.flip,r.bumped,r.landSpins,r.landFlips,r.capped()?1:0,r.training?1:0,r.arcade?1:0,r.sway()};
        }
        @UsedByGodot public float[] trace(){
            float[] out=new float[round.trace.size()];
            for(int i=0;i<out.length;i++)out[i]=round.trace.get(i);
            return out;
        }
        @UsedByGodot public double[] splits(){
            double[] out=new double[round.splits.size()];
            for(int i=0;i<out.length;i++)out[i]=round.splits.get(i);
            return out;
        }
        @UsedByGodot public void sound(boolean on,boolean music){if(on)audio.start(music);else audio.stop();}
        @UsedByGodot public void chime(double tone){audio.chime((float)tone);}
        @UsedByGodot public void leave(){game.runOnUiThread(game::finish);}
        /** Écran allumé pendant une descente, comme sur iPhone. */
        @UsedByGodot public void awake(boolean on){
            game.runOnUiThread(()->{
                if(on)game.getWindow().addFlags(android.view.WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
                else game.getWindow().clearFlags(android.view.WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
            });
        }
        /** Appareil chaud ou économie de batterie. */
        @UsedByGodot public boolean calm(){
            PowerManager power=(PowerManager)game.getSystemService(Context.POWER_SERVICE);
            return power!=null && (power.isPowerSaveMode() || Build.VERSION.SDK_INT>=29 && power.getCurrentThermalStatus()>=PowerManager.THERMAL_STATUS_SEVERE);
        }
        private void vibrate(int ms,int strength){
            Vibrator v=(Vibrator)game.getSystemService(Context.VIBRATOR_SERVICE);
            if(v!=null && v.hasVibrator())v.vibrate(VibrationEffect.createOneShot(ms,v.hasAmplitudeControl()?strength:VibrationEffect.DEFAULT_AMPLITUDE));
        }
    }

    /** Neige, vent, signaux et musique, mélangés sur un fil dédié. */
    private static final class Audio {
        private static final int RATE=44100;
        final Sound.Snow snow=new Sound.Snow(RATE);
        private static volatile float[] loop;
        private final AudioManager manager;
        private volatile boolean running,music;
        private Thread thread;
        private int cursor;
        Audio(Context context){manager=(AudioManager)context.getSystemService(AUDIO_SERVICE);}
        synchronized void start(boolean wanted){
            // La musique déjà lancée par le joueur continue, celle du jeu se tait.
            if(running){music=wanted && music || wanted && !foreign;return;}
            foreign=manager.isMusicActive();
            music=wanted && !foreign;
            running=true;
            thread=new Thread(this::run,"Son");
            thread.start();
        }
        private boolean foreign;
        synchronized void stop(){
            running=false;
            snow.wind=0;snow.glide=0;snow.carve=0;snow.scrape=0;
            if(thread!=null)try{thread.join(400);}catch(InterruptedException e){Thread.currentThread().interrupt();}
            thread=null;
        }
        void chime(float tone){snow.tone=tone;snow.chimes++;}
        void update(Descent r){
            float pace=(float)Math.min(1,Math.max(0,(r.glide-2)/24)),on=!r.playing || r.airborne || r.falling?0:1;
            snow.wind=r.playing?.05f+pace*pace*.85f:0;
            snow.glide=on*(.15f+.85f*pace);
            snow.carve=on*(float)Math.min(1,Math.max(0,Math.abs(r.lateral)*.8*r.load))*(.3f+.7f*pace);
            snow.scrape=on*(float)Math.min(1,Math.max(0,Math.max(r.brake,r.skid)))*(.35f+.65f*pace);
        }
        private void run(){
            android.os.Process.setThreadPriority(android.os.Process.THREAD_PRIORITY_AUDIO);
            if(loop==null)new Thread(()->loop=Sound.Music.render(RATE),"Musique").start();
            AudioTrack track;
            try{
                int size=AudioTrack.getMinBufferSize(RATE,AudioFormat.CHANNEL_OUT_MONO,AudioFormat.ENCODING_PCM_16BIT);
                track=new AudioTrack.Builder()
                    .setAudioAttributes(new AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_GAME).setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION).build())
                    .setAudioFormat(new AudioFormat.Builder().setSampleRate(RATE).setChannelMask(AudioFormat.CHANNEL_OUT_MONO).setEncoding(AudioFormat.ENCODING_PCM_16BIT).build())
                    .setBufferSizeInBytes(Math.max(size*2,8192)).setTransferMode(AudioTrack.MODE_STREAM).build();
                track.play();
            }catch(RuntimeException e){running=false;return;}
            short[] part=new short[512];
            while(running){
                float[] tune=music?loop:null;
                for(int i=0;i<part.length;i++){
                    float v=snow.next();
                    if(tune!=null){v+=tune[cursor]*.5f;if(++cursor>=tune.length)cursor=0;}
                    part[i]=(short)(32767*Math.max(-1,Math.min(1,v)));
                }
                if(track.write(part,0,part.length)<0)break;
            }
            track.release();
        }
    }
}

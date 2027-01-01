package fr.jgrosjean.skiomigo;

public class EngineTest {
    static Engine engine=new Engine();
    static long time;
    static double alt=1500,lat=45;
    static void go(int n,double climb,double speed){
        for(int i=0;i<n;i++){
            time+=1000;
            alt+=climb;
            lat+=speed/111195;
            if(!engine.add(new Engine.Point(time,lat,6.5,alt,speed)))throw new AssertionError(time);
        }
    }
    public static void main(String[] args){
        for(int i=0;i<2;i++){
            go(300,1,3);go(60,0,0);go(75,-2,12);go(1,-2,60);go(74,-2,12);
        }
        Engine.Stats s=engine.stats(75);
        assert s.runs==2 && s.lifts==2;
        assert Math.abs(s.drop-600)<10 && Math.abs(s.ascent-600)<10;
        assert Math.abs(s.max-12)<.1 && Math.abs(s.average-12)<.6;
        assert Math.abs(s.distance-3600)<150;
        assert !engine.add(new Engine.Point(time+1000,0,0,500,40));
        assert !engine.add(new Engine.Point(time,lat,6.5,alt,3));
        engine=new Engine();
        go(1,0,0);time+=999000;go(1,-100,0);
        engine.paused=900000;
        assert engine.stats(75).duration==100 && engine.stats(75).runs==0;
        go(24,-1,10);
        assert engine.stats(75).runs==0;
        go(1,-1,10);
        assert engine.stats(75).runs==1;
        System.out.println("Engine OK");
    }
}

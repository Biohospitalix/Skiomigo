package fr.jgrosjean.skiomigo;
// Alpsmigo · core/outings/android · generated package name
import java.util.ArrayList;
import java.io.*;

class OutingEngine {
    enum Sport {
        SKIING(55,1), MOTORCYCLING(100,1), CYCLING(40,1), HIKING(12,.5);
        final double maximum, moving;
        Sport(double maximum, double moving){this.maximum=maximum;this.moving=moving;}
    }
    private final Sport sport;
    private double offset=Double.NaN;
    private int window;
    OutingEngine(Sport sport){this.sport=sport;}

    double altitude(double gps, double barometer, boolean reliable){
        if(!Double.isFinite(barometer))return gps;
        if(reliable){
            double measured=gps-barometer;
            offset=Double.isFinite(offset)?offset+.005*(measured-offset):measured;
        }
        return Double.isFinite(offset)?barometer+offset:gps;
    }

    private boolean jump(double dt, double distance){
        if(dt<=0)return true;
        if(sport==Sport.SKIING)return dt<30 && distance>sport.maximum*dt+80;
        return dt<=30 && distance>=sport.maximum*dt;
    }

    Point sample(long time,double lat,double lon,double alt,double accuracy,double speed){
        Point prev=last(), probe=new Point(time,lat,lon,alt,0);
        double estimate=0;
        if(prev!=null){
            double dt=(time-prev.time)/1000., d=probe.distanceTo(prev);
            if(jump(dt,d))return null;
            if(dt>=.5 && dt<10 && d>accuracy/2 && d/dt<(sport==Sport.SKIING?45:sport.maximum))estimate=d/dt;
        }
        return new Point(time,lat,lon,alt,speed>=0 && speed<=sport.maximum?speed:estimate);
    }

    static final class Point {
        final long time;
        final double lat, lon, alt;
        double raw;
        double speed, distance, moving;
        Point(long time, double lat, double lon, double alt, double speed) {
            this.time=time; this.lat=lat; this.lon=lon; this.alt=alt;
            raw=speed>=0 && Double.isFinite(speed) ? speed : 0;
        }
        double distanceTo(Point p) {
            double x=Math.sin(Math.toRadians(lat-p.lat)/2), y=Math.sin(Math.toRadians(lon-p.lon)/2);
            double a=x*x+Math.cos(Math.toRadians(lat))*Math.cos(Math.toRadians(p.lat))*y*y;
            return 12742000*Math.asin(Math.sqrt(Math.min(1,a)));
        }
    }
    final ArrayList<Point> points=new ArrayList<>();
    double top=-Double.MAX_VALUE;
    long paused;
    Point last(){return points.isEmpty()?null:points.get(points.size()-1);}
    boolean add(Point p){
        int i=points.size();
        Point a=last();
        double dt=a==null?0:(p.time-a.time)/1000.;
        if(!(Math.abs(p.lat)<=90 && Math.abs(p.lon)<=180 && Double.isFinite(p.alt))) return false;
        if(a!=null && jump(dt,a.distanceTo(p))) return false;
        if(p.raw>sport.maximum)p.raw=0;
        points.add(p);
        top=Math.max(p.alt,top);
        p.speed=p.raw;
        if(a==null)return true;
        p.distance=a.distance; p.moving=a.moving;
        if(dt>30){
            window=i; split(i);
            return true;
        }
        if(i-window==1)p.speed=Math.min(a.raw,p.raw);
        else {
            double b=points.get(i-2).raw;
            p.speed=Math.max(Math.min(a.raw,b),Math.min(p.raw,Math.max(a.raw,b)));
        }
        double step=a.distanceTo(p);
        if(p.speed>=sport.moving && step/dt<(sport==Sport.SKIING?50:sport.maximum)){p.distance+=step; p.moving+=dt;}
        segment(i,p);
        return true;
    }
    void segment(int i, Point p){}
    void split(int i){}

    void append(DataOutputStream out, Point p)throws IOException{
        out.writeLong(p.time); out.writeDouble(p.lat); out.writeDouble(p.lon);
        out.writeDouble(p.alt); out.writeDouble(p.raw); out.writeLong(paused);
    }
    void readPoint(DataInputStream in)throws IOException{
        Point p=new Point(in.readLong(),in.readDouble(),in.readDouble(),in.readDouble(),in.readDouble());
        long pause=in.readLong();
        if(add(p))paused=pause;
    }
}

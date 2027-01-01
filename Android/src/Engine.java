package fr.jgrosjean.skiomigo;

import java.util.*;

final class Engine extends OutingEngine {
    Engine(){ super(Sport.SKIING); }
    final ArrayList<int[]> closed=new ArrayList<>();
    int phase, start, extreme, high, low;
    @Override void split(int i){
        close(); phase=0; start=extreme=high=low=i;
    }
    @Override void segment(int i, Point p){
        if(phase==0){
            if(p.alt<points.get(low).alt)low=i;
            if(p.alt>points.get(high).alt)high=i;
            if(p.alt-points.get(low).alt>12){phase=1;start=low;extreme=i;}
            else if(points.get(high).alt-p.alt>12){phase=-1;start=high;extreme=i;}
        } else {
            double delta=(p.alt-points.get(extreme).alt)*phase;
            if(delta>=0)extreme=i;
            else if(delta < -12){close();phase=-phase;start=extreme;extreme=i;}
        }
    }
    /** Un pic GPS isolé ne doit créer ni remontée ni descente fictives. */
    @Override boolean add(Point p){
        Point a=last();
        if(a!=null){
            double dt=(p.time-a.time)/1000.;
            if(dt>0 && dt<=30 && Math.abs(p.alt-a.alt)>10+15*dt)return false;
        }
        return super.add(p);
    }
    boolean valid(){return phase!=0 && (points.get(extreme).alt-points.get(start).alt)*phase>=25;}
    void close(){if(valid())closed.add(new int[]{start,extreme,phase});}
    List<int[]> segments(){
        ArrayList<int[]> all=new ArrayList<>(closed);
        if(valid())all.add(new int[]{start,extreme,phase});
        return all;
    }
    static class Stats {
        int runs,lifts;
        double distance,drop,ascent,max,average,duration,calories,moving;
    }
    Stats stats(int weight){
        Stats s=new Stats();
        if(last()==null)return s;
        s.duration=Math.max(0,last().time-points.get(0).time-paused)/1000.;
        double lift=0;
        for(int[] segment:segments()){
            Point a=points.get(segment[0]),b=points.get(segment[1]);
            if(segment[2]<0){
                s.runs++; s.distance+=b.distance-a.distance; s.drop+=a.alt-b.alt; s.moving+=b.moving-a.moving;
                for(int j=segment[0];j<=segment[1];j++)s.max=Math.max(s.max,points.get(j).speed);
            } else {
                s.lifts++; s.ascent+=b.alt-a.alt; lift+=(b.time-a.time)/1000.;
            }
        }
        if(s.moving>0)s.average=s.distance/s.moving;
        s.calories=weight*(6*s.moving+1.5*lift+1.8*Math.max(0,s.duration-s.moving-lift))/3600;
        return s;
    }
}

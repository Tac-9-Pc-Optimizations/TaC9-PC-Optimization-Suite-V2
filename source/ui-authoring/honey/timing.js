export const STAGES=Object.freeze([
  [0,0],[1.1,1.65],[3.5,4.4],[5.9,8.6],[6.65,10.2],[9.55,13.25],[9.85,14.2]
]);
export const DURATION=9.85;

function mapTime(value,inColumn,outColumn){
  for(let i=1;i<STAGES.length;i++){
    const a=STAGES[i-1],b=STAGES[i];
    if(value<=b[inColumn]){
      const t=Math.max(0,(value-a[inColumn])/(b[inColumn]-a[inColumn]));
      return a[outColumn]+t*(b[outColumn]-a[outColumn]);
    }
  }
  return STAGES.at(-1)[outColumn];
}
export const storyTime=time=>mapTime(time,0,1);
export const playbackTime=stage=>mapTime(stage,1,0);

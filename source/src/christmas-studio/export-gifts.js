import * as THREE from 'three';
import {GLTFExporter} from 'three/addons/exporters/GLTFExporter.js';
import {giftCues} from './gifts.js';

export async function exportGifts(pose,camera,room){
  const scene=new THREE.Scene(),tracks=[],records=[],frames=49,width=3840,height=2160;
  const regions=[[.187,.55,.483,1],[.50,.50,.837,1],[.365,.55,.665,1]];
  const times=Array.from({length:frames},(_,n)=>n/60);
  pose(3.5,false,camera,room);
  for(let i=0;i<pose.items.length;i++){
    const {root,lid,tissue}=pose.items[i];
    lid.name='Lid_'+i;tissue.name='Tissue_'+i;tissue.visible=true;
    const copy=root.clone();copy.name='Gift_'+i;
    const remove=[];
    copy.traverse(o=>{if(o.isMesh&&(o.material?.isShadowMaterial||o.material?.isMeshBasicMaterial))remove.push(o);});
    remove.forEach(o=>o.removeFromParent());
    scene.add(copy);
    const pivot=root.position.clone().project(camera);
    const rect=regions[i].map((v,n)=>Math.round(v*(n%2?height:width)));
    records.push({region:rect,origin:[(pivot.x+1)/2,(1-pivot.y)/2],depth:root.position.clone().applyMatrix4(camera.matrixWorldInverse).z});
    const samples={lidPos:[],lidQuat:[],tissuePos:[],tissueScale:[]};
    for(const t of times){
      pose(giftCues[i]+t,false,camera,room);
      samples.lidPos.push(...lid.position);samples.lidQuat.push(...lid.quaternion);samples.tissuePos.push(...tissue.position);
      samples.tissueScale.push(...tissue.visible?tissue.scale.toArray():[.0001,.0001,.0001]);
    }
    tracks.push(new THREE.VectorKeyframeTrack(lid.name+'.position',times,samples.lidPos),new THREE.QuaternionKeyframeTrack(lid.name+'.quaternion',times,samples.lidQuat),new THREE.VectorKeyframeTrack(tissue.name+'.position',times,samples.tissuePos),new THREE.VectorKeyframeTrack(tissue.name+'.scale',times,samples.tissueScale));
    pose(3.5,false,camera,room);
  }
  const cam=camera.clone();cam.name='GiftCamera';scene.add(cam);
  scene.updateMatrixWorld(true);
  const buffer=await new GLTFExporter().parseAsync(scene,{binary:true,animations:[new THREE.AnimationClip('Unwrap',times.at(-1),tracks)],onlyVisible:false});
  return {glb:new Uint8Array(buffer).toBase64(),manifest:{frames,fps:60,width,height,gifts:records,renderer:'Blender Cycles gift passes'}};
}

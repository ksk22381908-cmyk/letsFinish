'use strict';
const path=require('node:path');
const {pathToFileURL}=require('node:url');
const {chromium}=require('playwright');
async function main(){
 const game=path.resolve(__dirname,'..','index.html');
 const browser=await chromium.launch({headless:true});
 try{
  const page=await browser.newPage({viewport:{width:390,height:844},hasTouch:true,isMobile:true,offline:true});
  const errors=[];page.on('pageerror',e=>{errors.push(e.message);console.error(e.message)});
  // Reproducible random draws. Accelerate only animation timestamps, never HP or game state.
  await page.addInitScript(()=>{
    let seed=17091;
    Math.random=()=>((seed=seed*16807%2147483647)/2147483647);
    const raf=window.requestAnimationFrame.bind(window);
    window.requestAnimationFrame=cb=>raf(t=>cb(t*3));
  });
  await page.goto(pathToFileURL(game).href);
  await page.waitForFunction(()=>imgs.length===10&&imgs.every(i=>i.complete&&i.naturalWidth>0));
  await page.locator('#start').click({timeout:12000});
  if(await page.locator('#strip button canvas').count()!==3)throw Error('Missing reels');
  await page.evaluate(()=>{
    const assert=requirement=>{if(!requirement)throw Error('Slot rules failed')};
    assert(linesFor([[1,0,2],[3,1,3],[0,0,1]]).length===1);
    assert(linesFor([[1,0,2],[3,1,3],[0,0,2]]).length===0);
    assert(linesFor([[1,1,1],[3,1,3],[1,1,1]]).length===3);
    assert(linesFor([[1,0,1],[3,4,3],[1,3,1]]).length===2);
    // Check shield pixels and actual movement/contact before resetting the fixture.
    reset();mobs=[];respawn=10;fire=10;keys.d=true;
    const sample=(y)=>{
      g.save();g.translate(100,100);drawShield(58);g.restore();
      return Array.from(g.getImageData(96,16+2*y,1,1).data).slice(0,3).join();
    };
    const move=()=>{for(let i=0;i<80;i++)step(.025)};
    if(sample(11)!=='53,70,105')throw Error('Empty shield');
    move();
    if(sample(11)!=='114,255,224'||sample(5)!=='53,70,105')throw Error('Half shield');
    move();step(.025);keys.d=false;
    if(p.dodge!==1||sample(7)!=='16,57,75')throw Error('Ready shield');
    create(0,p.x,p.y);step(.025);
    if(p.hp!==100||p.dodge!==0||inv<=0||sample(11)!=='53,70,105')throw Error('Block failed');
    inv=0;create(0,p.x,p.y);step(.025);
    if(p.hp>=100)throw Error('Shield blocked twice');
    console.log('Shield fill, ready, one block and discharge PASS');
    reset();
    // Isolated payout fixture. Reload before the seeded playthrough.
    reels=[[1,0,2],[3,1,3],[0,0,1]];stops=[1,1,1];faces=[0,1,0];
    const calls=[];attack=(id,n)=>calls.push([id,n]);
    resolveSpin();advanceJack(.85);
    assert(JSON.stringify(calls)==='[[0,2],[1,1],[1,3]]');
  });
  await page.reload();
  await page.locator('#start').click();
  await page.waitForFunction(()=>time>3.1);
  await page.evaluate(()=>{
    if(spins||pulling||coins<30)throw Error('Auto spin');
    window.initialStop=stops[0];
    window.lowPoint=0;
    new MutationObserver(()=>{window.lowPoint=Math.max(window.lowPoint,$('knob').transform.baseVal.getItem(0).matrix.f)})
      .observe($('knob'),{attributes:true});
    $('lever').addEventListener('click',()=>{
      const after=coins;pull();
      if(coins!==after||coins>=30)throw Error('Incorrect cost or double pull');
    },{once:true});
  });
  await page.locator('#strip button').first().tap();
  await page.waitForSelector('#strip button.lock',{timeout:2500});
  await page.locator('#lever').tap();
  await page.waitForFunction(()=>spins>=1,null,{timeout:12000});
  await page.evaluate(()=>{
    if(window.lowPoint<70||$('knob').transform.baseVal.getItem(0).matrix.f!==18||
       stops[0]!==window.initialStop||spins!==1)throw Error('Lever or HOLD failed');
  });
  console.log('Lever motion, cost, line rules PASS');
  console.log('Offline start, hold and spin PASS. Playing one round...');
  const start=Date.now();let ended=false;
  while(Date.now()-start<420000){
    if(errors.length)throw Error(errors.join('; '));
    const state=await page.evaluate(()=>({mode,kills,time,spins,jacks,lv}));
    if(state.mode==='end'){ended=true;console.log('Game over',state);break}
    if(state.mode==='level'){
      if(await page.locator('.mix9 strong').count()!==5)throw Error('Missing reel weights');
      const opts=await page.locator('.option').allTextContents();
      let i=opts.findIndex(t=>t.includes('복제'));
      if(i<0)i=opts.findIndex(t=>!t.includes('회복')&&!t.includes('충전'));
      await page.locator('.option').nth(Math.max(i,0)).click();
    }else if(state.mode==='evolve')await page.locator('#go').click();
    else if(state.mode==='run'&&await page.locator('#lever').isEnabled()){
      await page.keyboard.press('Space');await page.waitForTimeout(200);
    }else await page.waitForTimeout(350);
  }
  if(!ended)throw Error('No game over within 7 minutes. Test failed.');
  await page.locator('#go').click();
  await page.waitForFunction(()=>mode==='run'&&p.hp===100&&lv===1&&spins===0&&Math.floor(coins)===30&&!pulling,null,{timeout:2500});
  if(errors.length)throw Error(errors.join('; '));console.log('Restart PASS');
 }finally{await browser.close()}
}
main().catch(e=>{console.error(e);process.exitCode=1});

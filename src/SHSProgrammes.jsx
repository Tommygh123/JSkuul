import React,{useState,useRef} from 'react';
import {Pencil,Plus} from 'lucide-react';
import {supabase as db} from './lib/supabase';
import './SHSProgrammes.css';
export default function SHSProgrammes({id,rows,reload}){
 const [query,Q]=useState(''); const [edit,E]=useState(null),[form,F]=useState(null),[busy,B]=useState(false),[msg,M]=useState('');
 const [pending,P]=useState({}); const locks=useRef(new Set()); const refresh=useRef(Promise.resolve()); const [errors,X]=useState({});
 const programmes=rows.filter(r=>r.kind==='programme').sort((a,b)=>a.data.name.localeCompare(b.data.name));
 async function save(e){e.preventDefault();B(true);M('');try{const r=await db.rpc('school_save_programme',{p_school:id,p_id:edit,p_name:form.name,p_active:form.active});if(r.error)throw r.error;F(null);E(null);await sync();M('Programme saved.')}catch(e){M(e.message)}finally{B(false)}}
 async function toggle(r,next){
 if(locks.current.has(r.id))return;
 const previous=offered(r);locks.current.add(r.id);P(p=>({...p,[r.id]:next}));X(p=>({...p,[r.id]:null}));M('');
 try{const q=await db.rpc('school_save_programme',{p_school:id,p_id:r.id,p_name:r.data.name,p_active:next});if(q.error)throw q.error;M('Programme status updated.');}
 catch(e){X(p=>({...p,[r.id]:e.message||'Unable to save programme'}));P(p=>({...p,[r.id]:previous}));}
 finally{locks.current.delete(r.id);P(p=>({...p}));if(locks.current.size===0){refresh.current=refresh.current.catch(()=>{}).then(()=>reload());try{await refresh.current}catch(e){M("Saved status may require a refresh.")}}}
 }
 const offered=r=>pending[r.id]??(r.data.active!==false);
 async function sync(){await refresh.current.catch(()=>{});await reload();P({});}

 return <section className="shs-programmes"><div className="shs-heading"><div><h3>Programme directory</h3><p>Enable the programmes your school offers. Existing student records are retained.</p></div><button type="button" disabled={busy||locks.current.size>0} onClick={()=>{E(null);F({name:'',active:true})}}><Plus size={16}/> Add programme</button></div>{form&&<form className="shs-form" onSubmit={save}><label>Programme name<input required maxLength={120} value={form.name} onChange={e=>F({...form,name:e.target.value})}/></label><button disabled={busy||locks.current.size>0}>Save programme</button><button type="button" onClick={()=>{F(null);E(null)}}>Cancel</button></form>}<label>Search programmes<input value={query} onChange={e=>Q(e.target.value)} placeholder="Name or code"/></label><p role="status">{msg}</p><div className="shs-scroll"><table><thead><tr><th>Code</th><th>Programme</th><th>Offered</th><th>Action</th></tr></thead><tbody>{programmes.filter(r=>`${r.data.name} ${r.data.code||''}`.toLowerCase().includes(query.toLowerCase())).map(r=><tr key={r.id}><td>{r.data.code||'—'}</td><td>{r.data.name}</td><td><input type="checkbox" aria-label={'Offer '+r.data.name} checked={offered(r)} disabled={busy||!!form||locks.current.has(r.id)} onChange={e=>toggle(r,e.target.checked)}/>{locks.current.has(r.id)&&<small role="status"> Saving…</small>}{errors[r.id]&&<small role="alert" style={{display:"block",color:"#a12430"}}>{errors[r.id]}</small>}</td><td><button type="button" className="shs-icon" title="Edit programme" aria-label={'Edit '+r.data.name} disabled={busy||locks.current.size>0} onClick={()=>{E(r.id);F({name:r.data.name,active:offered(r)})}}><Pencil size={18}/></button></td></tr>)}</tbody></table></div><p>{programmes.filter(offered).length} programmes offered</p></section>
}

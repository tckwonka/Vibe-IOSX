// Fuenf verbreitete Web-Editoren auf einer Seite, Aufruf ueber test.js
import 'quill/dist/quill.snow.css';
import Quill from 'quill';
import {EditorView, basicSetup} from 'codemirror';
import {EditorState} from 'prosemirror-state'; import {EditorView as PV} from 'prosemirror-view'; import {schema} from 'prosemirror-schema-basic'; import {exampleSetup} from 'prosemirror-example-setup'; import {DOMParser} from 'prosemirror-model';
import {createEditor,$getRoot} from 'lexical'; import {registerRichText} from '@lexical/rich-text';
import * as monaco from 'monaco-editor/editor/editor.main.js';
window.MonacoEnvironment={getWorker(){return new Worker(URL.createObjectURL(new Blob([''])))}};
const get=window.get={};
const q=new Quill('#quill',{theme:'snow'}); get.quill=()=>q.getText().replace(/\n$/,'')+'|'+JSON.stringify(q.getContents().ops.filter(o=>o.attributes));
const cm=new EditorView({extensions:[basicSetup],parent:document.getElementById('cm')}); get.cm=()=>cm.state.doc.toString()+'|[]';
const pm=new PV(document.getElementById('pm'),{state:EditorState.create({doc:DOMParser.fromSchema(schema).parse(document.createElement('div')),plugins:exampleSetup({schema,menuBar:false})})}); get.pm=()=>{const t=[];pm.state.doc.forEach(n=>t.push(n.textContent));return t.join('\n')+'|'+(pm.dom.querySelector('strong')?.textContent||'')};
const lx=createEditor({onError(e){throw e}}); lx.setRootElement(document.getElementById('lx')); registerRichText(lx); get.lx=()=>lx.getEditorState().read(()=>$getRoot().getTextContent().replace(/\n\n/g,'\n'))+'|'+(document.querySelector('#lx [style*=bold],#lx strong,#lx b')?.textContent||'');
const mo=monaco.editor.create(document.getElementById('mo'),{value:'',language:'plaintext',autoClosingBrackets:'never',quickSuggestions:false}); get.mo=()=>mo.getValue()+'|[]';
window.ready=1;

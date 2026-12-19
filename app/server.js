const express = require('express');
const app = express(); app.use(express.json());
const products = [{id:1,name:'Laptop',price:65000},{id:2,name:'Headphones',price:2500}];
app.get('/healthz',(_,res)=>res.json({status:'ok'}));
app.get('/api/products',(_,res)=>res.json(products));
app.post('/api/checkout',(req,res)=>{const items=req.body.items;if(!Array.isArray(items)||!items.length||items.some(x=>!Number.isInteger(x.id)||!Number.isInteger(x.quantity)||x.quantity<1||!products.some(p=>p.id===x.id)))return res.status(400).json({error:'invalid items'});const total=items.reduce((sum,x)=>sum+products.find(p=>p.id===x.id).price*x.quantity,0);res.json({orderId:'demo-'+Date.now(),total,currency:'INR',status:'simulated'});});
app.get('/',(_,res)=>res.type('html').send('<h1>Ecom demo</h1><p>GET /api/products; POST /api/checkout</p>'));
if(require.main===module)app.listen(3000,'0.0.0.0');module.exports=app;

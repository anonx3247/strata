ints = {"I8":(-2**7,2**7-1),"I16":(-2**15,2**15-1),"I32":(-2**31,2**31-1),"I64":(-2**63,2**63-1),
        "U8":(0,2**8-1),"U16":(0,2**16-1),"U32":(0,2**32-1),"U64":(0,2**64-1)}
fmt = {"F16":(11,-14,15),"BF16":(8,-126,127),"F32":(24,-126,127),"Float":(53,-1022,1023)}
def overflow(f):
    p,emin,emax=fmt[f]; return 2**(emax+1)-2**(emax-p)
fname={"F16":"f16","BF16":"bf16","F32":"f32","Float":"f64"}
out=[]
def emit(doc, sig):
    out.append("\n".join("/// "+d for d in doc)+"\n"+sig+"\n")
for t,(tlo,thi) in ints.items():
    for s,(slo,shi) in ints.items():
        if s==t: continue
        if tlo<=slo and shi<=thi:
            emit([f"`x` as an `{t}`: every `{s}` fits."], f"builtin fn {t.lower()}(x: {s}) -> {t}")
        else:
            emit([f"`x` as an `{t}`, or `Err(OutOfRange)` outside {tlo} ..= {thi}."],
                 f"builtin fn {t.lower()}(x: {s}) -> Result[{t}, OutOfRange]")
for t in ["F16","BF16","F32","Float"]:
    for s in list(ints)+["Int"]:
        if t=="Float" and s=="Int": continue
        fits = s!="Int" and max(-ints[s][0],ints[s][1]) < overflow(t)
        if fits:
            emit([f"The nearest `{t}` to `x`, ties to even: every `{s}` is finite there."], f"builtin fn {fname[t]}(x: {s}) -> {t}")
        else:
            emit([f"The nearest `{t}` to `x`, ties to even, or `Err(OutOfRange)` where",
                  "that is infinite."], f"builtin fn {fname[t]}(x: {s}) -> Result[{t}, OutOfRange]")
order=["F16","BF16","F32","Float"]
for t in order:
    for s in order:
        if s==t: continue
        ps,emins,emaxs=fmt[s]; pt,emint,emaxt=fmt[t]
        maxs=2**(emaxs+1)-2**(emaxs-ps+1)
        exact = pt>=ps and emint<=emins and emaxt>=emaxs
        fits = maxs < overflow(t)
        if exact:
            emit([f"`x` as a `{t}`, exactly."], f"builtin fn {fname[t]}(x: {s}) -> {t}")
        elif fits:
            emit([f"The nearest `{t}` to `x`, ties to even: every `{s}` is finite there."], f"builtin fn {fname[t]}(x: {s}) -> {t}")
        else:
            emit([f"The nearest `{t}` to `x`, ties to even, or `Err(OutOfRange)` where",
                  "that is infinite."], f"builtin fn {fname[t]}(x: {s}) -> Result[{t}, OutOfRange]")
for s in ["F16","BF16","F32"]:
    p,emin,emax=fmt[s]; maxs=2**(emax+1)-2**(emax-p+1)
    for n,how in [("truncated_i64","with its fraction dropped (toward 0)"),("rounded_i64","rounded to the nearest whole number (ties away from 0)")]:
        if maxs < 2**63:
            emit([f"`x` {how} as an `I64`: every `{s}` fits."], f"builtin fn {n}(x: {s}) -> I64")
        else:
            emit([f"`x` {how} as an `I64`, or `Err(OutOfRange)` when that",
                  "doesn't fit."], f"builtin fn {n}(x: {s}) -> Result[I64, OutOfRange]")
open("target/ed/core_conversions.st","w").write("\n".join(out))
print(len(out), sum(1 for o in out if "Result" not in o.strip().split("\n")[-1]))

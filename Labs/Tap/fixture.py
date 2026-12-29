"""Synthetic question only. Compare the KWS-selected interval with FirstTurn's check."""
import pathlib, subprocess, tempfile, wave, re, array, plistlib, sys
root=pathlib.Path(__file__).resolve().parents[2]
version=plistlib.loads((root/"Info.plist").read_bytes())["CFBundleShortVersionString"]
app=root/"Delivery"/version/"VCALL.app/Contents/MacOS/VCALL"
marker=sys.argv[2:]==["--marker"]
with tempfile.TemporaryDirectory() as tmp:
    f=pathlib.Path(tmp)/"speech.wav"
    subprocess.run(["say","-v","Samantha","-r","185","--file-format=WAVE","--data-format=LEI16@16000","-o",str(f),
                    "Hey Chat, say purple train seven." if marker else "Hey Chat what does shawty mean?"],check=True,timeout=12)
    with wave.open(str(f)) as src:
        assert src.getnchannels()==1 and src.getsampwidth()==2
        params=src.getparams()
        data=bytes(32000)+src.readframes(src.getnframes())+bytes(32000)
    with wave.open(str(f),"wb") as dst:
        dst.setparams(params)
        dst.writeframes(data)
    result=subprocess.check_output([app,"--check-turn",f,"Hey Chat"],text=True)
    print(result,end="")
    start=int(re.search(r'first token (\d+)',result)[1])
    samples=array.array("h",data)[start:]
    assert f'Verified once {len(samples)} samples, endpoint true' in result
    # Bound level to -100 dBFS even in case of a mute failure.
    peak=max(map(abs,samples))
    pcm=array.array("f")
    last=0.
    for s in samples:
        x=s*1e-5/peak
        pcm.extend(((2*last+x)/3,(last+2*x)/3,x))
        last=x
    pathlib.Path(sys.argv[1]).write_bytes(pcm.tobytes())

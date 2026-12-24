return function(add)
    local function tool(id,title,help,callback,args,echo)
        add({id=id,title=title,category="Player tools",target="many",alive=true,
            description=help,args=args,echo=echo},callback)
    end
    tool("heal","Heal","Restore maximum health.",function(c) c.target:SetHealth(c.target:GetMaxHealth()) end,
        nil,"{A} healed {T}")
    tool("armor","Armor","Set an exact armor amount.",function(c)
        c.target:SetArmor(c.args.amount)
        c.entry.reason=c.args.amount.." armor"
    end,{{kind="int",key="amount",label="Armor",min=0,max=255,default=100}},"{A} set the armor for {T} to {amount}")
    tool("freeze","Freeze","Stop player movement.",function(c) c.freeze(c.target,true) end,nil,"{A} froze {T}")
    tool("unfreeze","Unfreeze","Release a frozen player.",function(c) c.freeze(c.target,false) end,nil,"{A} unfroze {T}")
end

import assert from "node:assert/strict";
import { describe, it } from "node:test";

import { network } from "hardhat";
import { Block } from "ethers";
//import { keccak256, encodeFunctionData, stringToBytes, Address } from "viem";

describe("PancakeSwap", async function () {
  const { ethers } = await network.connect();
  const [sender, test] = await ethers.getSigners();

  console.log(sender.address," ",test.address);

  const pancakeFactory = await ethers.deployContract("PancakeFactory",[sender.address]);
  const wbnb = await ethers.deployContract("WBNB");
  const pancakeRouter = await ethers.deployContract("PancakeRouter",[pancakeFactory,wbnb]);
  const mainToken = await ethers.deployContract("MainToken",[1000000000000000000n,sender.address]);
  const subToken = await ethers.deployContract("MainToken",[2000000000000000000n,sender.address]);

  it("Should able to create PancakePair and addLiquidity", async function () {
    const init_code_hash = await pancakeFactory.INIT_CODE_PAIR_HASH();
    console.log(init_code_hash);
    await mainToken.approve(pancakeRouter,1000000000000000000n);
    await subToken.approve(pancakeRouter,1000000000000000000n);

    const dBlockNumber = await ethers.provider.getBlockNumber();
    const dblock = await ethers.provider.getBlock(dBlockNumber);

    await pancakeRouter.addLiquidity(
      mainToken,
      subToken,
      1000000000000000000n,
      1000000000000000000n,
      0n,
      0n,
      sender.address,
      dblock ? dblock.timestamp + 100 : 0
    );
    const f1 = await pancakeFactory.getPair(mainToken,subToken);
    const lp = await ethers.getContractAt("PancakePair",f1);
    assert(await lp.balanceOf(sender.address) > 0);
  });

  it("Should able to swap", async function () {
    const f1 = await pancakeRouter.getAmountsOut(100000000000000000n,[subToken,mainToken]);  
    await subToken.approve(pancakeRouter,100000000000000000n);
    const dBlockNumber = await ethers.provider.getBlockNumber();
    const dblock = await ethers.provider.getBlock(dBlockNumber);
    await pancakeRouter.swapExactTokensForTokens(
      100000000000000000n,
      0n,
      [subToken,mainToken],
      sender.address,
      dblock ? dblock.timestamp + 100 : 0
    )
    assert.equal((f1 as bigint[])[1], await mainToken.balanceOf(sender.address));
    assert.equal(900000000000000000n, await subToken.balanceOf(sender.address));

    const f2 = await pancakeRouter.getAmountsOut(100000000000000000n,[subToken,mainToken]);    
    assert((f2 as bigint[])[1] < (f1 as bigint[])[1]);
  });

});
